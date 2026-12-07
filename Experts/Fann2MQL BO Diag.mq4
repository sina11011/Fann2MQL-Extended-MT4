#property strict
#property version   "2.10"
#property description "Binary Opportunity System DIAGNOSTIC: staged logging and DLL-call tracing"

#include <BinaryModel.mqh>

//====================================================================
// Inputs
//====================================================================
input int    AutoRunEveryNBars       = 0;       // 0=disable automatic analysis
input bool   AutoTriggerInitiallyOn = true;
input double MinCallConfidence       = 70.0;
input double MinPutConfidence        = 70.0;

input int    MaxInitialSamples       = 10000;
input int    InitialEpochs           = 120;
input double DesiredTrainingMSE      = 0.002;
input double MinFavorablePoints      = 1.5;

input int    ReplayCapacity          = 256;
input int    OnlineReplayEpochs      = 2;

input bool   EnableAlerts            = true;
input bool   EnablePushNotifications = false;
input bool   LogSignalResults        = true;

//====================================================================
// Constants and global state
//====================================================================
#define BOS_INPUTS  256
#define BOS_OUTPUTS 4

int      g_ann = -1;
bool     g_autoEnabled = false;
datetime g_lastChartBar = 0;
datetime g_lastCallSignalTime = 0;
datetime g_lastPutSignalTime = 0;
int      g_barsSinceAutoRun = 0;

string   g_symbolKey = "";
string   g_modelFile = "";
string   g_trainFile = "";
string   g_validFile = "";
string   g_replayFile = "";
string   g_replayStateFile = "";
string   g_pendingPrefix = "";
string   g_logFile         = "";   // Symbol-specific diagnostic log filename

string   BOS_AUTO_BUTTON = "BOS_AUTO_TRIGGER";
string   BOS_RUN_BUTTON  = "BOS_RUN_NOW";

//====================================================================
// Symbol-specific file naming
// Simple symbols retain the exact requested pattern:
// B.O.Model_EURUSD.net
// Invalid filename characters are encoded to avoid collisions.
//====================================================================
string BOS_SymbolToken(string symbol)
{
   string out = "";
   for(int i=0; i<StringLen(symbol); i++)
   {
      int c = StringGetCharacter(symbol,i);
      bool safe = ((c>=48 && c<=57) || (c>=65 && c<=90) ||
                   (c>=97 && c<=122) || c==46 || c==95 || c==45);
      if(safe)
         out += StringSubstr(symbol,i,1);
      else
         out += StringFormat("~%02X",c);
   }
   if(StringLen(out)==0) out="UNKNOWN";
   return out;
}

string BOS_DataPath(string fileName)
{
   return TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL4\\Files\\"+fileName;
}

//====================================================================
// Diagnostic logging
// Every important stage is written and flushed before risky DLL calls.
// Log file: MQL4\\Files\\B.O.Diagnostic_<SYMBOL>.log
//====================================================================
void BOS_Log(string message)
{
   string line=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS)+
               " | "+Symbol()+" | "+message+"\r\n";
   Print("[BOS-DIAG] ",message);

   int h=FileOpen(g_logFile,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI);
   if(h==INVALID_HANDLE)
      h=FileOpen(g_logFile,FILE_WRITE|FILE_TXT|FILE_ANSI);

   if(h==INVALID_HANDLE)
   {
      Print("[BOS-DIAG] LOG FILE ERROR: ",GetLastError(),
            " | file=",g_logFile);
      return;
   }

   FileSeek(h,0,SEEK_END);
   FileWriteString(h,line);
   FileFlush(h);
   FileClose(h);
}

void BOS_LogCall(string stage)
{
   BOS_Log("BEFORE DLL: "+stage);
}

void BOS_LogReturn(string stage,int result)
{
   BOS_Log("AFTER DLL: "+stage+" | result="+IntegerToString(result));
}

void BOS_InitFileNames()
{
   g_symbolKey       = BOS_SymbolToken(Symbol());
   g_modelFile       = "B.O.Model_"+g_symbolKey+".net";
   g_trainFile       = "B.O.Train_"+g_symbolKey+".data";
   g_validFile       = "B.O.Valid_"+g_symbolKey+".data";
   g_replayFile      = "BOP_"+g_symbolKey+"_Replay.bin";
   g_replayStateFile = "BOP_"+g_symbolKey+"_Replay.state";
   g_pendingPrefix   = "BOP_"+g_symbolKey+"_Pending_";
   g_logFile         = "B.O.Diagnostic_"+g_symbolKey+".log";
}

string BOS_PendingFile(datetime signalTime,bool isCall)
{
   return g_pendingPrefix+IntegerToString((int)signalTime)+
          (isCall?"_C.bin":"_P.bin");
}

//====================================================================
// Notifications and chart controls
//====================================================================
void BOS_Notify(string message)
{
   Print(message);
   if(EnableAlerts) Alert(message);
   if(EnablePushNotifications) SendNotification(message);
}

void BOS_UpdateAutoButton()
{
   if(ObjectFind(0,BOS_AUTO_BUTTON)<0) return;
   string caption = "Auto Trig";
   ObjectSetString(0,BOS_AUTO_BUTTON,OBJPROP_TEXT,caption);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_BGCOLOR,
                    (g_autoEnabled ? clrDarkGreen : clrDimGray));
   ChartRedraw(0);
}

void BOS_CreateButtons()
{
   if(ObjectFind(0,BOS_AUTO_BUTTON)>=0) ObjectDelete(0,BOS_AUTO_BUTTON);
   if(ObjectFind(0,BOS_RUN_BUTTON)>=0)  ObjectDelete(0,BOS_RUN_BUTTON);

   ObjectCreate(0,BOS_AUTO_BUTTON,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_XDISTANCE,10);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_YDISTANCE,20);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_XSIZE,145);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_YSIZE,24);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_FONTSIZE,8);
   BOS_UpdateAutoButton();

   ObjectCreate(0,BOS_RUN_BUTTON,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_XDISTANCE,165);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_YDISTANCE,20);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_XSIZE,125);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_YSIZE,24);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_BGCOLOR,clrSteelBlue);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_FONTSIZE,8);
   ObjectSetString(0,BOS_RUN_BUTTON,OBJPROP_TEXT,"Man Trig");
   ChartRedraw(0);
}

//====================================================================
// Initial training helpers
//====================================================================
string BOS_Number(double value)
{
   return DoubleToString(value,10);
}

void BOS_WriteVectorLine(int handle,double &values[])
{
   string line="";
   for(int i=0;i<ArraySize(values);i++)
   {
      if(i>0) line+=" ";
      line+=BOS_Number(values[i]);
   }
   FileWriteString(handle,line+"\r\n");
}

void BOS_BuildTargets(string symbol,int shift,double &target[])
{
   ArrayResize(target,BOS_OUTPUTS);
   double entry=iClose(symbol,PERIOD_M1,shift);
   double bestCall=-1.0e100;
   double bestPut=-1.0e100;
   int callExpiry=3;
   int putExpiry=3;

   for(int minutes=3; minutes<=30; minutes++)
   {
      int futureShift=shift-minutes;
      double future=iClose(symbol,PERIOD_M1,futureShift);
      if(future<=0.0) continue;

      double callMove=future-entry;
      double putMove=entry-future;
      if(callMove>bestCall)
      {
         bestCall=callMove;
         callExpiry=minutes;
      }
      if(putMove>bestPut)
      {
         bestPut=putMove;
         putExpiry=minutes;
      }
   }

   double minMove=MinFavorablePoints*MarketInfo(symbol,MODE_POINT);
   target[0]=BM_ExpiryTarget(callExpiry);
   target[1]=(bestCall>=minMove ? 1.0 : 0.0);
   target[2]=BM_ExpiryTarget(putExpiry);
   target[3]=(bestPut>=minMove ? 1.0 : 0.0);
}

int BOS_CountValidSamples(string symbol,int firstShift,int lastShift)
{
   int valid=0;
   double features[];
   for(int shift=lastShift; shift>=firstShift; shift--)
      if(BF_GetFeatures(symbol,shift,features)==BOS_INPUTS)
         valid++;
   return valid;
}

bool BOS_CreateDatasets(string symbol,int firstShift,int lastShift,int total)
{
   int trainCount=(int)MathFloor(total*0.80);
   int validCount=total-trainCount;

   BOS_Log("Opening dataset files. train="+g_trainFile+
           " validation="+g_validFile);
   ResetLastError();
   int hTrain=FileOpen(g_trainFile,FILE_WRITE|FILE_TXT|FILE_ANSI);
   int hValid=FileOpen(g_validFile,FILE_WRITE|FILE_TXT|FILE_ANSI);
   if(hTrain==INVALID_HANDLE || hValid==INVALID_HANDLE)
   {
      if(hTrain!=INVALID_HANDLE) FileClose(hTrain);
      if(hValid!=INVALID_HANDLE) FileClose(hValid);
      Print("Cannot create training datasets. Error=",GetLastError());
      return false;
   }

   FileWriteString(hTrain,IntegerToString(trainCount)+" 256 4\r\n");
   FileWriteString(hValid,IntegerToString(validCount)+" 256 4\r\n");

   int index=0;
   double features[];
   double targets[];
   for(int shift=lastShift; shift>=firstShift; shift--)
   {
      if(BF_GetFeatures(symbol,shift,features)!=BOS_INPUTS) continue;
      BOS_BuildTargets(symbol,shift,targets);

      int handle=(index<trainCount ? hTrain : hValid);
      BOS_WriteVectorLine(handle,features);
      BOS_WriteVectorLine(handle,targets);
      index++;
   }

   FileFlush(hTrain);
   FileFlush(hValid);
   FileClose(hTrain);
   FileClose(hValid);
   BOS_Log("Dataset writing completed. rows="+IntegerToString(index)+
           " expected="+IntegerToString(total));

   if(index!=total)
   {
      Print("Dataset count mismatch. Expected=",total," actual=",index);
      return false;
   }
   return true;
}

bool BOS_ValidateModel(int ann,int expectedCount)
{
   int h=FileOpen(g_validFile,FILE_READ|FILE_TXT|FILE_ANSI);
   if(h==INVALID_HANDLE)
   {
      Print("Cannot open validation dataset. Error=",GetLastError());
      return false;
   }

   // FANN text format header: sample count, input count, output count.
   FileReadNumber(h);
   FileReadNumber(h);
   FileReadNumber(h);

   double x[256];
   double y[4];
   for(int n=0;n<expectedCount;n++)
   {
      for(int i=0;i<BOS_INPUTS;i++) x[i]=FileReadNumber(h);
      for(int j=0;j<BOS_OUTPUTS;j++) y[j]=FileReadNumber(h);

      BOS_LogCall("f2M_test validation sample "+IntegerToString(n));
      int testResult=f2M_test(ann,x,y);
      BOS_LogReturn("f2M_test validation sample "+IntegerToString(n),testResult);
      if(testResult!=0)
      {
         FileClose(h);
         BOS_Log("Validation test failed at sample "+IntegerToString(n));
         return false;
      }
   }
   FileClose(h);

   BOS_LogCall("f2M_get_MSE after validation");
   double mse=f2M_get_MSE(ann);
   BOS_Log("AFTER DLL: f2M_get_MSE | value="+DoubleToString(mse,10));
   Print("Initial validation MSE = ",DoubleToString(mse,8));
   return (MathIsValidNumber(mse) && mse>=0.0);
}

bool BOS_TrainInitialModel()
{
   string symbol=Symbol();
   int m1Bars=iBars(symbol,PERIOD_M1);
   int m30Bars=iBars(symbol,PERIOD_M30);

   if(m1Bars<200 || m30Bars<130)
   {
      BOS_Log("Insufficient history. M1 bars="+IntegerToString(m1Bars)+
              " M30 bars="+IntegerToString(m30Bars));
      Print("Insufficient history. Load M1 and M30 history before training.");
      return false;
   }

   int lastShift=MathMin(m1Bars-100,(m30Bars-110)*30);
   lastShift=MathMin(lastShift,30+MaxInitialSamples);
   int firstShift=31;

   if(lastShift<firstShift+100)
   {
      BOS_Log("Not enough historical bars for dataset. lastShift="+
              IntegerToString(lastShift));
      Print("Not enough historical bars for the 256-feature dataset.");
      return false;
   }

   BOS_Log("Initial training: counting valid historical samples. M1 bars="+
           IntegerToString(m1Bars)+" M30 bars="+IntegerToString(m30Bars)+
           " firstShift="+IntegerToString(firstShift)+
           " lastShift="+IntegerToString(lastShift));
   int total=BOS_CountValidSamples(symbol,firstShift,lastShift);
   BOS_Log("Feature counting completed. Valid samples="+IntegerToString(total));
   if(total<500)
   {
      BOS_Log("Too few valid samples: "+IntegerToString(total)+
              ". At least 500 required.");
      Print("Too few valid samples: ",total,". At least 500 required.");
      return false;
   }
   Print("Valid historical samples: ",total);

   BOS_Log("Creating training/validation datasets.");
   if(!BOS_CreateDatasets(symbol,firstShift,lastShift,total))
   {
      BOS_Log("Dataset creation FAILED. Error="+IntegerToString(GetLastError()));
      return false;
   }
   BOS_Log("Datasets created: "+g_trainFile+" and "+g_validFile);

   int trainCount=(int)MathFloor(total*0.80);
   int validCount=total-trainCount;
   BOS_LogCall("BM_Create / FANN network creation");
   int ann=BM_Create();
   BOS_Log("AFTER DLL: BM_Create | ann="+IntegerToString(ann));
   if(ann<0)
   {
      BOS_Log("FANN network creation FAILED.");
      return false;
   }

   BOS_LogCall("f2M_reset_MSE before initial training");
   int resetResult=f2M_reset_MSE(ann);
   BOS_LogReturn("f2M_reset_MSE before initial training",resetResult);
   string trainPath=BOS_DataPath(g_trainFile);
   BOS_Log("Training file path="+trainPath+
           " | epochs="+IntegerToString(InitialEpochs));
   BOS_LogCall("f2M_train_on_file_string");
   int trainResult=f2M_train_on_file_string(
      ann,trainPath,InitialEpochs,(float)DesiredTrainingMSE);
   BOS_LogReturn("f2M_train_on_file_string",trainResult);

   if(trainResult!=0)
   {
      Print("FANN train_on_file failed: ",trainResult);
      f2M_destroy(ann);
      return false;
   }

   BOS_LogCall("f2M_get_MSE after initial training");
   double trainMSE=f2M_get_MSE(ann);
   BOS_Log("AFTER DLL: f2M_get_MSE | value="+DoubleToString(trainMSE,10));
   Print("Initial training completed. Samples=",trainCount,
         " Epochs=",InitialEpochs,
         " MSE=",DoubleToString(trainMSE,8));

   BOS_LogCall("f2M_reset_MSE before validation");
   resetResult=f2M_reset_MSE(ann);
   BOS_LogReturn("f2M_reset_MSE before validation",resetResult);
   BOS_Log("Starting validation. Samples="+IntegerToString(validCount));
   if(!BOS_ValidateModel(ann,validCount))
   {
      Print("Validation failed. Model was not saved.");
      f2M_destroy(ann);
      return false;
   }

   string modelPath=BOS_DataPath(g_modelFile);
   BOS_LogCall("BM_Save initial trained model");
   bool saveResult=BM_Save(ann,modelPath);
   BOS_Log("AFTER DLL: BM_Save | result="+(saveResult?"true":"false"));
   if(!saveResult)
   {
      Print("Could not save model: ",modelPath,
            " error=",GetLastError());
      f2M_destroy(ann);
      return false;
   }

   Print("INITIAL TRAINING FINISHED. Model saved: ",g_modelFile);
   g_ann=ann; // Keep the trained network in memory.
   return true;
}

//====================================================================
// Model initialization. This is the ONLY place where model-file
// existence/loading is checked. No periodic file check is performed.
//====================================================================
bool BOS_EnsureModel()
{
   string modelPath=BOS_DataPath(g_modelFile);

   // IMPORTANT: Do not call the DLL loader when the model file is absent.
   // This check happens only once, during OnInit, as required.
   ResetLastError();
   bool modelExists=FileIsExist(g_modelFile);
   BOS_Log("Startup model check (the only model-file check): exists="+
           (modelExists?"true":"false")+" | path="+modelPath);

   if(modelExists)
   {
      BOS_LogCall("BM_Load existing model");
      g_ann=BM_Load(modelPath);
      BOS_Log("AFTER DLL: BM_Load | ann="+IntegerToString(g_ann));

      if(g_ann>=0)
      {
         BOS_Log("Existing model loaded successfully.");
         return true;
      }

      BOS_Log("Existing model load failed; initial training will begin.");
   }
   else
      BOS_Log("Model file absent. BM_Load is SKIPPED; no model-load DLL call.");

   return BOS_TrainInitialModel();
}

//====================================================================
// Replay buffer and online learning
//====================================================================
bool BOS_ReadReplayState(int &count,int &next)
{
   count=0;
   next=0;
   int h=FileOpen(g_replayStateFile,FILE_BIN|FILE_READ);
   if(h==INVALID_HANDLE) return true;

   count=FileReadInteger(h,INT_VALUE);
   next=FileReadInteger(h,INT_VALUE);
   FileClose(h);

   if(count<0 || count>ReplayCapacity || next<0 || next>=ReplayCapacity)
   {
      count=0;
      next=0;
      Print("Replay state invalid; resetting replay index.");
      return false;
   }
   return true;
}

bool BOS_WriteReplayState(int count,int next)
{
   int h=FileOpen(g_replayStateFile,FILE_BIN|FILE_WRITE);
   if(h==INVALID_HANDLE) return false;
   FileWriteInteger(h,count,INT_VALUE);
   FileWriteInteger(h,next,INT_VALUE);
   FileClose(h);
   return true;
}

bool BOS_ReplayAppendAndTrain(int ann,double &features[],double &target[])
{
   int count,next;
   BOS_ReadReplayState(count,next);

   int h=FileOpen(g_replayFile,FILE_BIN|FILE_READ|FILE_WRITE);
   if(h==INVALID_HANDLE)
      h=FileOpen(g_replayFile,FILE_BIN|FILE_WRITE);

   if(h==INVALID_HANDLE)
   {
      Print("Cannot open replay buffer. Error=",GetLastError());
      return false;
   }

   long recordBytes=260*8;
   FileSeek(h,(long)next*recordBytes,SEEK_SET);
   for(int i=0;i<BOS_INPUTS;i++) FileWriteDouble(h,features[i]);
   for(int j=0;j<BOS_OUTPUTS;j++) FileWriteDouble(h,target[j]);
   FileFlush(h);
   FileClose(h);

   count=MathMin(ReplayCapacity,count+1);
   next=(next+1)%ReplayCapacity;
   if(!BOS_WriteReplayState(count,next))
   {
      Print("Could not save replay state.");
      return false;
   }

   h=FileOpen(g_replayFile,FILE_BIN|FILE_READ);
   if(h==INVALID_HANDLE) return false;

   BOS_LogCall("f2M_reset_MSE before online replay training");
   int replayReset=f2M_reset_MSE(ann);
   BOS_LogReturn("f2M_reset_MSE before online replay training",replayReset);
   int oldest=(next-count+ReplayCapacity)%ReplayCapacity;

   for(int epoch=0;epoch<OnlineReplayEpochs;epoch++)
   {
      for(int r=0;r<count;r++)
      {
         int slot=(oldest+r)%ReplayCapacity;
         FileSeek(h,(long)slot*recordBytes,SEEK_SET);

         double x[256];
         double y[4];
         for(int a=0;a<BOS_INPUTS;a++) x[a]=FileReadDouble(h);
         for(int b=0;b<BOS_OUTPUTS;b++) y[b]=FileReadDouble(h);

         BOS_LogCall("f2M_train online replay epoch="+IntegerToString(epoch)+
                     " record="+IntegerToString(r));
         int onlineTrainResult=f2M_train(ann,x,y);
         BOS_LogReturn("f2M_train online replay",onlineTrainResult);
         if(onlineTrainResult!=0)
         {
            FileClose(h);
            BOS_Log("Online replay training failed.");
            return false;
         }
      }
   }
   FileClose(h);

   // Save to the same symbol-specific model path. This can recreate a
   // model file deleted while the Expert was running; it does not retrain
   // from scratch or trigger a new startup check.
   BOS_LogCall("BM_Save after online replay");
   bool onlineSave=BM_Save(ann,BOS_DataPath(g_modelFile));
   BOS_Log("AFTER DLL: BM_Save online | result="+(onlineSave?"true":"false"));
   return onlineSave;
}

//====================================================================
// Pending signal persistence and outcome processing
//====================================================================
bool BOS_SavePending(datetime signalTime,datetime expiryTime,
                     double entryPrice,bool isCall,int expiryMinutes,
                     double &outputs[],double &features[])
{
   string name=BOS_PendingFile(signalTime,isCall);
   if(FileIsExist(name))
   {
      Print("Pending signal already exists; duplicate signal suppressed: ",name);
      return false;
   }
   int h=FileOpen(name,FILE_BIN|FILE_WRITE);
   if(h==INVALID_HANDLE)
   {
      Print("Cannot create pending signal file ",name,
            " error=",GetLastError());
      return false;
   }

   FileWriteDouble(h,(double)expiryTime);
   FileWriteDouble(h,entryPrice);
   FileWriteDouble(h,isCall?1.0:-1.0);
   FileWriteDouble(h,(double)expiryMinutes);
   for(int i=0;i<BOS_OUTPUTS;i++) FileWriteDouble(h,outputs[i]);
   for(int j=0;j<BOS_INPUTS;j++) FileWriteDouble(h,features[j]);
   FileClose(h);
   return true;
}

void BOS_ProcessOnePending(string fileName)
{
   double predicted[4] = {0.0, 0.0, 0.0, 0.0};
   int h=FileOpen(fileName,FILE_BIN|FILE_READ);
   if(h==INVALID_HANDLE) return;

   datetime expiryTime=(datetime)FileReadDouble(h);
   double entryPrice=FileReadDouble(h);
   double direction=FileReadDouble(h);
   int expiryMinutes=(int)FileReadDouble(h);

   for(int i=0;i<BOS_OUTPUTS;i++) predicted[i]=FileReadDouble(h);

   double features[256];
   for(int j=0;j<BOS_INPUTS;j++) features[j]=FileReadDouble(h);
   FileClose(h);

   if(TimeCurrent()<expiryTime+1) return;

   int shift=iBarShift(Symbol(),PERIOD_M1,expiryTime-1,false);
   if(shift<1) return;

   datetime barOpen=iTime(Symbol(),PERIOD_M1,shift);
   if(barOpen<=0 || barOpen+60<expiryTime) return;

   double exitPrice=iClose(Symbol(),PERIOD_M1,shift);
   if(exitPrice<=0.0) return;

   bool isCall=(direction>0.0);
   bool won=(isCall ? exitPrice>entryPrice : exitPrice<entryPrice);

   // Keep the other direction's previous output as the source version did.
   // Only the realized direction's expiry/confidence target is replaced.
   double target[4];
   for(int k=0;k<BOS_OUTPUTS;k++) target[k]=predicted[k];

   if(isCall)
   {
      target[0]=BM_ExpiryTarget(expiryMinutes);
      target[1]=(won?1.0:0.0);
   }
   else
   {
      target[2]=BM_ExpiryTarget(expiryMinutes);
      target[3]=(won?1.0:0.0);
   }

   BOS_Log("Processing expired pending signal: "+fileName+
           " | direction="+(isCall?"CALL":"PUT")+
           " | won="+(won?"true":"false"));
   bool updated=BOS_ReplayAppendAndTrain(g_ann,features,target);
   string side=(isCall?"CALL":"PUT");
   string result=(won?"WIN":"LOSS");
   string report=StringFormat(
      "%s %s %s | expiry=%d min | entry=%s | exit=%s | online_update=%s",
      Symbol(),side,result,expiryMinutes,
      DoubleToString(entryPrice,Digits),
      DoubleToString(exitPrice,Digits),(updated?"OK":"FAILED"));

   if(LogSignalResults) Print(report);
   FileDelete(fileName);
}

void BOS_ProcessPendingSignals()
{
   string found;
   string files[];
   int total=0;

   long search=FileFindFirst(g_pendingPrefix+"*.bin",found);
   if(search<0) return;

   do
   {
      ArrayResize(files,total+1);
      files[total]=found;
      total++;
   }
   while(FileFindNext(search,found));
   FileFindClose(search);

   // Process a snapshot of names so deleting a file cannot skip the next one.
   for(int i=0;i<total;i++)
      BOS_ProcessOnePending(files[i]);
}

//====================================================================
// Model inference and signal generation
//====================================================================
void BOS_RunInference()
{
   if(g_ann<0)
   {
      Print("Model is not initialized in memory.");
      return;
   }

   double features[];
   if(BF_GetFeatures(Symbol(),1,features)!=BOS_INPUTS)
   {
      Print("Feature extraction failed. Check M1/M5/M15/M30 history.");
      return;
   }

   double outputs[];
   BOS_LogCall("BM_Predict inference");
   bool predictResult=BM_Predict(g_ann,features,outputs);
   BOS_Log("AFTER DLL: BM_Predict | result="+(predictResult?"true":"false"));
   if(!predictResult)
   {
      Print("FANN inference failed.");
      return;
   }

   int callExpiry=BM_ExpiryFromOutput(outputs[0]);
   int putExpiry=BM_ExpiryFromOutput(outputs[2]);
   double callConfidence=outputs[1]*100.0;
   double putConfidence=outputs[3]*100.0;

   double entry=iClose(Symbol(),PERIOD_M1,1);
   datetime signalTime=iTime(Symbol(),PERIOD_M1,1)+60;
   if(entry<=0.0 || signalTime<=0) return;

   if(callConfidence>=MinCallConfidence &&
      signalTime!=g_lastCallSignalTime)
   {
      datetime callExpiryTime=signalTime+callExpiry*60;
      if(BOS_SavePending(signalTime,callExpiryTime,entry,true,
                         callExpiry,outputs,features))
      {
         g_lastCallSignalTime=signalTime;
         BOS_Notify(StringFormat(
            "%s | CALL | expiry %d min | confidence %.1f%% | reference %s",
            Symbol(),callExpiry,callConfidence,DoubleToString(entry,Digits)));
      }
   }

   if(putConfidence>=MinPutConfidence &&
      signalTime!=g_lastPutSignalTime)
   {
      datetime putExpiryTime=signalTime+putExpiry*60;
      if(BOS_SavePending(signalTime,putExpiryTime,entry,false,
                         putExpiry,outputs,features))
      {
         g_lastPutSignalTime=signalTime;
         BOS_Notify(StringFormat(
            "%s | PUT | expiry %d min | confidence %.1f%% | reference %s",
            Symbol(),putExpiry,putConfidence,DoubleToString(entry,Digits)));
      }
   }
}

//====================================================================
// MT4 event handlers
//====================================================================
int OnInit()
{
   if(AutoRunEveryNBars<0 ||
      MinCallConfidence<0.0 || MinCallConfidence>100.0 ||
      MinPutConfidence<0.0 || MinPutConfidence>100.0 ||
      MaxInitialSamples<500 || InitialEpochs<1 ||
      DesiredTrainingMSE<=0.0 || MinFavorablePoints<0.0 ||
      ReplayCapacity<10 || ReplayCapacity>5000 ||
      OnlineReplayEpochs<1)
   {
      Print("Invalid input parameters.");
      return INIT_PARAMETERS_INCORRECT;
   }

   BOS_InitFileNames();
   BOS_Log("==================================================");
   BOS_Log("Diagnostic Expert starting. Version 2.10-DIAG");
   BOS_Log("Terminal data path="+TerminalInfoString(TERMINAL_DATA_PATH));
   BOS_Log("Symbol="+Symbol()+" timeframe="+IntegerToString(Period()));
   BOS_Log("==================================================");
   g_autoEnabled=(AutoTriggerInitiallyOn && AutoRunEveryNBars>0);

   BOS_Log("Creating chart controls.");
   BOS_CreateButtons();
   BOS_Log("Chart controls created.");

   // The model is checked/loaded/trained only once, at startup.
   BOS_Log("Entering BOS_EnsureModel.");
   if(!BOS_EnsureModel())
   {
      BOS_Log("BOS_EnsureModel FAILED; Expert initialization will fail.");
      Print("BinaryOpportunitySystem initialization failed.");
      return INIT_FAILED;
   }

   g_lastChartBar=iTime(Symbol(),Period(),0);
   g_barsSinceAutoRun=0;

   BOS_Log("BinaryOpportunitySystem initialized successfully.");
   Print("BinaryOpportunitySystem initialized.");
   Print("Symbol=",Symbol()," Model=",g_modelFile,
         " Architecture=256-128-64-32-16-8-4",
         " AutoEveryNBars=",AutoRunEveryNBars,
         " AutoEnabled=",g_autoEnabled);

   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   BOS_Log("OnDeinit called. reason="+IntegerToString(reason));
   ObjectDelete(0,BOS_AUTO_BUTTON);
   ObjectDelete(0,BOS_RUN_BUTTON);

   if(g_ann>=0)
   {
      BOS_LogCall("f2M_destroy during OnDeinit");
      int destroyResult=f2M_destroy(g_ann);
      BOS_LogReturn("f2M_destroy during OnDeinit",destroyResult);
      g_ann=-1;
   }
}

void OnChartEvent(const int id,const long &lparam,
                  const double &dparam,const string &sparam)
{
   if(id!=CHARTEVENT_OBJECT_CLICK) return;

   if(sparam==BOS_AUTO_BUTTON)
   {
      if(AutoRunEveryNBars<=0)
      {
         g_autoEnabled=false;
         Print("Automatic trigger is disabled because AutoRunEveryNBars=0.");
      }
      else
         g_autoEnabled=!g_autoEnabled;

      BOS_UpdateAutoButton();
      return;
   }

   if(sparam==BOS_RUN_BUTTON)
   {
      // Manual inference is independent of the automatic trigger state.
      BOS_Log("Manual trigger pressed.");
      BOS_RunInference();
      ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_STATE,false);
      return;
   }
}

void OnTick()
{
   if(g_ann<0) return;

   // Pending outcomes are processed regardless of automatic inference state.
   BOS_ProcessPendingSignals();

   datetime currentChartBar=iTime(Symbol(),Period(),0);
   if(currentChartBar<=0 || currentChartBar==g_lastChartBar) return;

   g_lastChartBar=currentChartBar;

   if(!g_autoEnabled || AutoRunEveryNBars<=0) return;

   g_barsSinceAutoRun++;
   if(g_barsSinceAutoRun>=AutoRunEveryNBars)
   {
      g_barsSinceAutoRun=0;
      BOS_Log("Automatic trigger fired after configured closed bars.");
      BOS_RunInference();
   }
}
