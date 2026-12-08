
#property strict
#property version   "2.25"
#property description "Binary Opportunity System - Silent NO OPPORTUNITY gating (BinaryModel compatibility)"

#include <BinaryModel.mqh>

//====================================================================
// Inputs
//====================================================================
input int    AutoRunEveryNBars        = 0;       // 0=disabled; N=every N closed M1 bars
input bool   AutoTriggerInitiallyOn  = true;

input double MinCallConfidence        = 70.0;
input double MinPutConfidence         = 70.0;

input int    MaxInitialSamples        = 10000; // Deprecated: all available history is used
input int    InitialEpochs            = 120;
input double DesiredTrainingMSE       = 0.002;
input double MinFavorablePoints       = 1.5;

input int    ReplayCapacity           = 256;
input int    OnlineReplayEpochs       = 2;

input bool   EnableAlerts             = true;
input bool   EnablePushNotifications  = false;
input bool   LogSignalResults         = true;

//====================================================================
// Constants and global state
//====================================================================
#define BOS_INPUTS  256
#define BOS_OUTPUTS 4
#define BOS_PENDING_MAGIC 1112493873

int      g_ann = -1;

bool     g_autoEnabled = false;
bool     g_initialTrainingComplete = false;
bool     g_onlineTraining = false;
bool     g_trainingInProgress = false;
bool     g_inferenceRunning = false;

datetime g_lastM1BarOpen = 0;
datetime g_nextAutoDue = 0;

datetime g_lastCallSignalTime = 0;
datetime g_lastPutSignalTime  = 0;

string   g_symbolKey = "";
string   g_modelFile = "";
string   g_trainFile = "";
string   g_validFile = "";
string   g_replayFile = "";
string   g_replayStateFile = "";
string   g_pendingPrefix = "";
string   g_logFile = "";

string BOS_AUTO_BUTTON = "BOS_AUTO_TRIGGER";
string BOS_RUN_BUTTON  = "BOS_RUN_NOW";

//====================================================================
// Symbol-specific file naming
//====================================================================
string BOS_SymbolToken(string symbol)
{
   string out = "";

   for(int i=0; i<StringLen(symbol); i++)
   {
      int c = StringGetCharacter(symbol,i);

      bool safe = ((c>=48 && c<=57) ||
                   (c>=65 && c<=90) ||
                   (c>=97 && c<=122) ||
                   c==46 || c==95 || c==45);

      if(safe)
         out += StringSubstr(symbol,i,1);
      else
         out += StringFormat("~%02X",c);
   }

   if(StringLen(out)==0)
      out="UNKNOWN";

   return out;
}

string BOS_DataPath(string fileName)
{
   return TerminalInfoString(TERMINAL_DATA_PATH)+
          "\\MQL4\\Files\\"+fileName;
}

void BOS_InitFileNames()
{
   g_symbolKey       = BOS_SymbolToken(Symbol());
   g_modelFile       = "B.O.Model_"+g_symbolKey+".net";
   g_trainFile       = "B.O.Train_"+g_symbolKey+".data";
   g_validFile       = "B.O.Valid_"+g_symbolKey+".data";
   g_replayFile      = "BOP_"+g_symbolKey+"_ReplayV2.bin";
   g_replayStateFile = "BOP_"+g_symbolKey+"_ReplayV2.state";
   g_pendingPrefix   = "BOP_"+g_symbolKey+"_Pending_";
   g_logFile         = "B.O.Diagnostic_"+g_symbolKey+".log";
}

string BOS_PendingFile(datetime signalTime,bool isCall)
{
   return g_pendingPrefix+
          IntegerToString((int)signalTime)+
          (isCall?"_C.bin":"_P.bin");
}

//====================================================================
// Logging
//====================================================================
void BOS_Log(string message)
{
   string line=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS)+
               " | "+Symbol()+" | "+message+"\r\n";

   Print("[BOS] ",message);

   int h=FileOpen(g_logFile,
                  FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI);

   if(h==INVALID_HANDLE)
      h=FileOpen(g_logFile,FILE_WRITE|FILE_TXT|FILE_ANSI);

   if(h==INVALID_HANDLE)
   {
      Print("[BOS] Log file error: ",GetLastError());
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
   BOS_Log("AFTER DLL: "+stage+
           " | result="+IntegerToString(result));
}

//====================================================================
// Notifications and chart controls
//====================================================================
void BOS_Notify(string message)
{
   Print(message);

   if(EnableAlerts)
      Alert(message);

   if(EnablePushNotifications)
      SendNotification(message);
}

void BOS_UpdateAutoButton()
{
   if(ObjectFind(0,BOS_AUTO_BUTTON)<0)
      return;

   bool initialBusy=(!g_initialTrainingComplete);

   ObjectSetString(0,BOS_AUTO_BUTTON,OBJPROP_TEXT,
                   initialBusy ? "Auto (Init...)" : "Auto Trig");

   // Auto remains enabled during inference/online training. A due event is
   // deferred by the scheduler, subject to the configured grace window.
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_BGCOLOR,
                    initialBusy ? clrDimGray :
                    (g_autoEnabled ? clrDarkGreen : clrDimGray));
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_SELECTABLE,!initialBusy);
   ObjectSetInteger(0,BOS_AUTO_BUTTON,OBJPROP_STATE,false);

   ChartRedraw(0);
}

void BOS_UpdateManualButton()
{
   if(ObjectFind(0,BOS_RUN_BUTTON)<0)
      return;

   bool locked=(!g_initialTrainingComplete ||
                g_trainingInProgress ||
                g_onlineTraining ||
                g_inferenceRunning);

   string label="Man Trig";
   if(!g_initialTrainingComplete)
      label="Init...";
   else if(g_trainingInProgress || g_onlineTraining)
      label="Training...";
   else if(g_inferenceRunning)
      label="Analyzing...";

   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_BGCOLOR,
                    locked ? clrDimGray : clrSteelBlue);
   ObjectSetString(0,BOS_RUN_BUTTON,OBJPROP_TEXT,label);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_SELECTABLE,!locked);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_STATE,false);
   ChartRedraw(0);
}

void BOS_CreateButtons()
{
   if(ObjectFind(0,BOS_AUTO_BUTTON)>=0)
      ObjectDelete(0,BOS_AUTO_BUTTON);

   if(ObjectFind(0,BOS_RUN_BUTTON)>=0)
      ObjectDelete(0,BOS_RUN_BUTTON);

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
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,BOS_RUN_BUTTON,OBJPROP_FONTSIZE,8);

   BOS_UpdateManualButton();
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
      if(i>0)
         line+=" ";

      line+=BOS_Number(values[i]);
   }

   FileWriteString(handle,line+"\r\n");
}

void BOS_BuildTargets(string symbol,int shift,double &target[])
{
   ArrayResize(target,BOS_OUTPUTS);
   ArrayInitialize(target,0.0);

   double entry=iClose(symbol,PERIOD_M1,shift);

   if(entry<=0.0)
      return;

   double bestCall=-1.0e100;
   double bestPut=-1.0e100;

   int callExpiry=0;
   int putExpiry=0;

   for(int minutes=3;minutes<=30;minutes++)
   {
      int futureShift=shift-minutes;

      if(futureShift<0)
         continue;

      double future=iClose(symbol,PERIOD_M1,futureShift);

      if(future<=0.0)
         continue;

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

   double minMove=MinFavorablePoints*
                  MarketInfo(symbol,MODE_POINT);

   // CALL opportunity
   if(callExpiry>0 && bestCall>=minMove)
   {
      target[0]=BM_ExpiryTarget(callExpiry);
      target[1]=1.0;
   }

   // PUT opportunity
   if(putExpiry>0 && bestPut>=minMove)
   {
      target[2]=BM_ExpiryTarget(putExpiry);
      target[3]=1.0;
   }
}

int BOS_CountValidSamples(string symbol,
                          int firstShift,
                          int lastShift)
{
   int valid=0;

   double features[];

   for(int shift=lastShift;shift>=firstShift;shift--)
   {
      if(BF_GetFeatures(symbol,shift,features)==BOS_INPUTS)
         valid++;
   }

   return valid;
}

bool BOS_CreateDatasets(string symbol,
                        int firstShift,
                        int lastShift,
                        int total)
{
   int trainCount=(int)MathFloor(total*0.80);
   int validCount=total-trainCount;

   int hTrain=FileOpen(g_trainFile,
                       FILE_WRITE|FILE_TXT|FILE_ANSI);

   int hValid=FileOpen(g_validFile,
                       FILE_WRITE|FILE_TXT|FILE_ANSI);

   if(hTrain==INVALID_HANDLE || hValid==INVALID_HANDLE)
   {
      if(hTrain!=INVALID_HANDLE)
         FileClose(hTrain);

      if(hValid!=INVALID_HANDLE)
         FileClose(hValid);

      BOS_Log("Cannot create initial datasets.");
      return false;
   }

   FileWriteString(hTrain,
                   IntegerToString(trainCount)+" 256 4 1\r\n");

   FileWriteString(hValid,
                   IntegerToString(validCount)+" 256 4 1\r\n");

   int index=0;

   double features[];
   double targets[];

   for(int shift=lastShift;shift>=firstShift;shift--)
   {
      if(BF_GetFeatures(symbol,shift,features)!=BOS_INPUTS)
         continue;

      BOS_BuildTargets(symbol,shift,targets);
      datetime sourceTime=iTime(symbol,PERIOD_M1,shift);
      if(sourceTime<=0) continue;
      int handle=(index<trainCount ? hTrain : hValid);
      FileWriteString(handle,DoubleToString((double)sourceTime,0)+"\r\n");
      BOS_WriteVectorLine(handle,features);
      BOS_WriteVectorLine(handle,targets);

      index++;
   }

   FileFlush(hTrain);
   FileFlush(hValid);

   FileClose(hTrain);
   FileClose(hValid);

   BOS_Log("Initial dataset rows="+IntegerToString(index));

   return (index==total);
}

double BOS_SampleWeight(datetime sampleTime,datetime newestTime)
{
   if(sampleTime<=0 || newestTime<=0 || sampleTime>newestTime) return 0.0;
   double ageDays=(double)(newestTime-sampleTime)/86400.0;
   return MathPow(2.0,-ageDays/7.0);
}

double BOS_WeightedDatasetMSE(int ann,int h,int rows,datetime newest)
{
   FileSeek(h,0,SEEK_SET);
   FileReadNumber(h); FileReadNumber(h); FileReadNumber(h); FileReadNumber(h);
   double weightedError=0.0,weightSum=0.0;
   double x[256],y[4];
   ArrayInitialize(x,0.0);
   ArrayInitialize(y,0.0);
   for(int n=0;n<rows;n++)
   {
      datetime ts=(datetime)FileReadNumber(h);
      for(int i=0;i<BOS_INPUTS;i++) x[i]=FileReadNumber(h);
      for(int j=0;j<BOS_OUTPUTS;j++) y[j]=FileReadNumber(h);
      double w=BOS_SampleWeight(ts,newest);
      if(w<=0.0 || f2M_run(ann,x)!=0) return -1.0;
      for(int k=0;k<BOS_OUTPUTS;k++)
      {
         double d=y[k]-f2M_get_output(ann,k);
         weightedError+=w*d*d;
      }
      weightSum+=w*BOS_OUTPUTS;
   }
   if(weightSum<=0.0) return -1.0;
   return weightedError/weightSum;
}

bool BOS_TrainWeightedDataset(int ann,string fileName,int expectedCount,int epochs,double desiredMSE)
{
   int h=FileOpen(fileName,FILE_READ|FILE_TXT|FILE_ANSI);
   if(h==INVALID_HANDLE) return false;
   int rows=(int)FileReadNumber(h), inputs=(int)FileReadNumber(h);
   int outputs=(int)FileReadNumber(h), format=(int)FileReadNumber(h);
   if(rows!=expectedCount || inputs!=BOS_INPUTS || outputs!=BOS_OUTPUTS || format!=1)
   { FileClose(h); BOS_Log("Weighted dataset header/version mismatch."); return false; }

   datetime newest=0;
   for(int n=0;n<rows;n++)
   {
      datetime ts=(datetime)FileReadNumber(h);
      if(ts>newest) newest=ts;
      for(int i=0;i<BOS_INPUTS+BOS_OUTPUTS;i++) FileReadNumber(h);
   }
   if(newest<=0) { FileClose(h); return false; }

   bool success=true;
   for(int epoch=0;epoch<epochs && success;epoch++)
   {
      FileSeek(h,0,SEEK_SET);
      FileReadNumber(h); FileReadNumber(h); FileReadNumber(h); FileReadNumber(h);
      for(int n=0;n<rows;n++)
      {
         datetime ts=(datetime)FileReadNumber(h);
         double x[256],y[4];
   ArrayInitialize(x,0.0);
   ArrayInitialize(y,0.0);
         for(int a=0;a<BOS_INPUTS;a++) x[a]=FileReadNumber(h);
         for(int b=0;b<BOS_OUTPUTS;b++) y[b]=FileReadNumber(h);
         double weight=BOS_SampleWeight(ts,newest);
         if(weight<=0.0 || !MathIsValidNumber(weight)) { success=false; break; }
         int result=f2M_train_weighted(ann,x,y,weight);
         if(result!=0)
         {
            BOS_Log("Weighted initial training DLL error. epoch="+IntegerToString(epoch)+
                    " sample="+IntegerToString(n)+" result="+IntegerToString(result));
            success=false; break;
         }
      }
      if(success)
      {
         double epochMSE=BOS_WeightedDatasetMSE(ann,h,rows,newest);
         if(!MathIsValidNumber(epochMSE) || epochMSE<0.0) success=false;
         else
         {
            BOS_Log("Weighted training epoch "+IntegerToString(epoch+1)+
                    "/"+IntegerToString(epochs)+" MSE="+DoubleToString(epochMSE,8));
            if(epochMSE<=desiredMSE) break;
         }
      }
   }
   FileClose(h);
   return success;
}

bool BOS_ValidateModel(int ann,int expectedCount)
{
   int h=FileOpen(g_validFile,FILE_READ|FILE_TXT|FILE_ANSI);
   if(h==INVALID_HANDLE) return false;
   int rows=(int)FileReadNumber(h), inputs=(int)FileReadNumber(h);
   int outputs=(int)FileReadNumber(h), format=(int)FileReadNumber(h);
   if(rows!=expectedCount || inputs!=BOS_INPUTS || outputs!=BOS_OUTPUTS || format!=1)
   { FileClose(h); return false; }

   datetime newest=0;
   for(int n=0;n<rows;n++)
   {
      datetime ts=(datetime)FileReadNumber(h);
      if(ts>newest) newest=ts;
      for(int i=0;i<BOS_INPUTS+BOS_OUTPUTS;i++) FileReadNumber(h);
   }
   if(newest<=0) { FileClose(h); return false; }

   FileSeek(h,0,SEEK_SET);
   FileReadNumber(h); FileReadNumber(h); FileReadNumber(h); FileReadNumber(h);
   double weightedError=0.0,weightSum=0.0;
   double x[256],y[4];
   ArrayInitialize(x,0.0);
   ArrayInitialize(y,0.0);
   for(int n=0;n<rows;n++)
   {
      datetime ts=(datetime)FileReadNumber(h);
      for(int i=0;i<BOS_INPUTS;i++) x[i]=FileReadNumber(h);
      for(int j=0;j<BOS_OUTPUTS;j++) y[j]=FileReadNumber(h);
      double w=BOS_SampleWeight(ts,newest);
      if(w<=0.0 || f2M_run(ann,x)!=0) { FileClose(h); return false; }
      for(int k=0;k<BOS_OUTPUTS;k++)
      {
         double d=y[k]-f2M_get_output(ann,k);
         weightedError+=w*d*d;
      }
      weightSum+=w*BOS_OUTPUTS;
   }
   FileClose(h);
   if(weightSum<=0.0) return false;
   double mse=weightedError/weightSum;
   Print("Initial weighted validation MSE = ",DoubleToString(mse,8));
   return (MathIsValidNumber(mse) && mse>=0.0);
}

//====================================================================
// Initial training
//====================================================================
bool BOS_TrainInitialModel()
{
   string symbol=Symbol();

   int m1Bars=iBars(symbol,PERIOD_M1);
   int m30Bars=iBars(symbol,PERIOD_M30);

   if(m1Bars<200 || m30Bars<130)
   {
      BOS_Log("Insufficient M1/M30 history.");
      return false;
   }

   int lastShift=MathMin(m1Bars-100,(m30Bars-110)*30);

   // Use all available aligned history; no age-based sample cutoff.

   int firstShift=31;

   if(lastShift<firstShift+100)
      return false;

   BOS_Log("Counting initial historical samples.");

   int total=BOS_CountValidSamples(symbol,
                                   firstShift,
                                   lastShift);

   BOS_Log("Valid initial samples="+IntegerToString(total));

   if(total<500)
      return false;

   if(!BOS_CreateDatasets(symbol,
                          firstShift,
                          lastShift,
                          total))
      return false;

   int trainCount=(int)MathFloor(total*0.80);
   int validCount=total-trainCount;

   BOS_LogCall("BM_Create");

   int ann=BM_Create();

   if(ann<0)
      return false;

   int resetResult=f2M_reset_MSE(ann);

   BOS_Log("Starting initial FANN training.");

   int trainResult=(BOS_TrainWeightedDataset(ann,g_trainFile,trainCount,
      InitialEpochs,DesiredTrainingMSE) ? 0 : -1);

   BOS_LogReturn("Initial training",trainResult);

   if(trainResult!=0)
   {
      f2M_destroy(ann);
      return false;
   }

   double trainMSE=f2M_get_MSE(ann);

   Print("Initial training completed. Samples=",
         trainCount,
         " Epochs=",InitialEpochs,
         " MSE=",DoubleToString(trainMSE,8));

   f2M_reset_MSE(ann);

   if(!BOS_ValidateModel(ann,validCount))
   {
      BOS_Log("Initial model validation failed.");
      f2M_destroy(ann);
      return false;
   }

   string modelPath=BOS_DataPath(g_modelFile);

   bool saved=BM_Save(ann,modelPath);

   if(!saved)
   {
      BOS_Log("Initial model save failed.");
      f2M_destroy(ann);
      return false;
   }

   g_ann=ann;

   BOS_Log("Initial training completed and model saved.");

   return true;
}

//====================================================================
// Daily model lifecycle
// The model file's modification date is the only date marker.
// Broker server date (TimeCurrent) determines whether it is current.
// Only model + initial train/validation datasets may be deleted here.
// Replay, replay state, pending/completed signals and logs are preserved.
//====================================================================
bool BOS_IsSameBrokerDate(datetime fileTime,datetime serverTime)
{
   if(fileTime<=0 || serverTime<=0)
      return false;

   return (TimeYear(fileTime)==TimeYear(serverTime) &&
           TimeMonth(fileTime)==TimeMonth(serverTime) &&
           TimeDay(fileTime)==TimeDay(serverTime));
}

bool BOS_DeleteIfExists(string fileName)
{
   if(!FileIsExist(fileName))
      return true;

   ResetLastError();

   if(!FileDelete(fileName))
   {
      BOS_Log("Cannot delete stale file: "+fileName+
              " | error="+IntegerToString(GetLastError()));
      return false;
   }

   BOS_Log("Deleted stale initial-training file: "+fileName);
   return true;
}

bool BOS_DeleteInitialModelFiles()
{
   // Deliberately do not touch replay, replay state, pending/completed
   // signal records, chart objects or diagnostic logs.
   bool modelDeleted=BOS_DeleteIfExists(g_modelFile);
   bool trainDeleted=BOS_DeleteIfExists(g_trainFile);
   bool validDeleted=BOS_DeleteIfExists(g_validFile);

   return (modelDeleted && trainDeleted && validDeleted);
}

bool BOS_EnsureModel()
{
   datetime brokerNow=TimeCurrent();
   bool modelExists=FileIsExist(g_modelFile);

   BOS_Log("Startup model existence="+
           (modelExists?"true":"false")+
           " | broker date="+TimeToString(brokerNow,TIME_DATE));

   if(modelExists)
   {
      ResetLastError();
      datetime modelModified=(datetime)FileGetInteger(
         g_modelFile,FILE_MODIFY_DATE);

      if(modelModified<=0)
      {
         BOS_Log("Cannot read model modification date. error="+
                 IntegerToString(GetLastError()));
         return false;
      }

      BOS_Log("Model modification date="+
              TimeToString(modelModified,TIME_DATE));

      if(!BOS_IsSameBrokerDate(modelModified,brokerNow))
      {
         BOS_Log("Model is not from the current broker date. "
                 "Removing model and initial datasets.");
         if(!BOS_DeleteInitialModelFiles())
            return false;
      }
      else
      {
         g_ann=BM_Load(BOS_DataPath(g_modelFile));

         if(g_ann>=0)
         {
            BOS_Log("Current-day model loaded.");
            return true;
         }

         BOS_Log("Current-day model load failed. "
                 "Removing model and rebuilding it.");
         if(!BOS_DeleteInitialModelFiles())
            return false;
      }
   }
   else
   {
      // A missing model always starts a clean initial-training cycle.
      // Remove only the two initial datasets if remnants exist.
      if(!BOS_DeleteInitialModelFiles())
         return false;
   }

   // With no model file present, the normal initial-training path runs.
   if(!BOS_TrainInitialModel())
      return false;

   // Verify that training actually produced a model dated today.
   if(!FileIsExist(g_modelFile))
   {
      BOS_Log("Initial training reported success but model file is missing.");
      return false;
   }

   datetime savedModified=(datetime)FileGetInteger(
      g_modelFile,FILE_MODIFY_DATE);

   if(!BOS_IsSameBrokerDate(savedModified,TimeCurrent()))
   {
      BOS_Log("Saved model modification date does not match broker date.");
      return false;
   }

   BOS_Log("Daily initial model training completed and verified.");
   return true;
}

//====================================================================
// Replay state
//====================================================================
bool BOS_ReadReplayState(int &count,int &next)
{
   count=0;
   next=0;

   int h=FileOpen(g_replayStateFile,
                  FILE_BIN|FILE_READ);

   if(h==INVALID_HANDLE)
      return true;

   count=FileReadInteger(h,INT_VALUE);
   next=FileReadInteger(h,INT_VALUE);

   FileClose(h);

   if(count<0 || count>ReplayCapacity ||
      next<0 || next>=ReplayCapacity)
   {
      count=0;
      next=0;
      return false;
   }

   return true;
}

bool BOS_WriteReplayState(int count,int next)
{
   int h=FileOpen(g_replayStateFile,
                  FILE_BIN|FILE_WRITE);

   if(h==INVALID_HANDLE)
      return false;

   FileWriteInteger(h,count,INT_VALUE);
   FileWriteInteger(h,next,INT_VALUE);

   FileClose(h);

   return true;
}

//====================================================================
// Append one completed sample to replay buffer.
// IMPORTANT: This function does NOT train the network.
//====================================================================
bool BOS_ReplayAppend(double &features[],
                      double &target[],
                      datetime sourceTime)
{
   if(ArraySize(features)!=BOS_INPUTS ||
      ArraySize(target)!=BOS_OUTPUTS || sourceTime<=0)
      return false;

   int count,next;

   if(!BOS_ReadReplayState(count,next))
   {
      BOS_Log("Replay state invalid.");
      return false;
   }

   int h=FileOpen(g_replayFile,
                  FILE_BIN|FILE_READ|FILE_WRITE);

   if(h==INVALID_HANDLE)
      h=FileOpen(g_replayFile,
                 FILE_BIN|FILE_WRITE);

   if(h==INVALID_HANDLE)
   {
      BOS_Log("Cannot open replay file.");
      return false;
   }

   long recordBytes=261*8;

   FileSeek(h,(long)next*recordBytes,SEEK_SET);

   for(int i=0;i<BOS_INPUTS;i++)
      FileWriteDouble(h,features[i]);

   for(int j=0;j<BOS_OUTPUTS;j++)
      FileWriteDouble(h,target[j]);
   FileWriteDouble(h,(double)sourceTime);

   FileFlush(h);
   FileClose(h);

   count=MathMin(ReplayCapacity,count+1);
   next=(next+1)%ReplayCapacity;

   if(!BOS_WriteReplayState(count,next))
      return false;

   return true;
}

//====================================================================
// One batch online training cycle.
// Called once after all newly expired signals have been collected.
//====================================================================
bool BOS_TrainReplayBatch()
{
   if(g_ann<0) return false;
   int count,next;
   if(!BOS_ReadReplayState(count,next)) return false;
   if(count<=0) return true;
   int h=FileOpen(g_replayFile,FILE_BIN|FILE_READ);
   if(h==INVALID_HANDLE) return false;

   g_trainingInProgress=true; g_onlineTraining=true;
   BOS_UpdateAutoButton(); BOS_UpdateManualButton();
   BOS_Log("WEIGHTED ONLINE TRAINING STARTED. Records="+IntegerToString(count));

   long recordBytes=261*8;
   int oldest=(next-count+ReplayCapacity)%ReplayCapacity;
   datetime newest=0;
   for(int r=0;r<count;r++)
   {
      int slot=(oldest+r)%ReplayCapacity;
      FileSeek(h,(long)slot*recordBytes+260*8,SEEK_SET);
      datetime ts=(datetime)FileReadDouble(h);
      if(ts>newest) newest=ts;
   }
   bool success=(newest>0);
   int resetResult=f2M_reset_MSE(g_ann);
   BOS_LogReturn("Weighted online reset MSE",resetResult);

   for(int epoch=0;epoch<OnlineReplayEpochs && success;epoch++)
   {
      for(int r=0;r<count;r++)
      {
         int slot=(oldest+r)%ReplayCapacity;
         FileSeek(h,(long)slot*recordBytes,SEEK_SET);
         double x[256],y[4];
   ArrayInitialize(x,0.0);
   ArrayInitialize(y,0.0);
         for(int a=0;a<BOS_INPUTS;a++) x[a]=FileReadDouble(h);
         for(int b=0;b<BOS_OUTPUTS;b++) y[b]=FileReadDouble(h);
         datetime ts=(datetime)FileReadDouble(h);
         double weight=BOS_SampleWeight(ts,newest);
         if(weight<=0.0 || !MathIsValidNumber(weight))
         { BOS_Log("Invalid replay sample weight. slot="+IntegerToString(slot)); success=false; break; }
         int result=f2M_train_weighted(g_ann,x,y,weight);
         if(result!=0)
         {
            BOS_Log("Weighted replay DLL error. epoch="+IntegerToString(epoch)+
                    " record="+IntegerToString(r)+" result="+IntegerToString(result));
            success=false; break;
         }
      }
   }
   FileClose(h);
   if(success && !BM_Save(g_ann,BOS_DataPath(g_modelFile)))
   { BOS_Log("Weighted online model save failed."); success=false; }

   g_onlineTraining=false; g_trainingInProgress=false;
   BOS_UpdateAutoButton(); BOS_UpdateManualButton();
   BOS_Log(success ? "WEIGHTED ONLINE TRAINING COMPLETED." :
                     "WEIGHTED ONLINE TRAINING FAILED.");
   return success;
}

//====================================================================
// Signal chart objects
//====================================================================
string BOS_SignalObjectBase(datetime signalTime,bool isCall)
{
   return "BOS_SIG_"+g_symbolKey+"_"+
          IntegerToString((int)signalTime)+
          (isCall?"_C":"_P");
}

void BOS_DrawSignal(datetime signalTime,
                    datetime expiryTime,
                    double entryPrice,
                    bool isCall,
                    int status,
                    bool won,
                    double exitPrice)
{
   datetime barTime=signalTime-60;
   int shift=iBarShift(Symbol(),PERIOD_M1,barTime,false);

   double point=MarketInfo(Symbol(),MODE_POINT);
   if(point<=0.0) point=Point;

   double markerPrice=entryPrice;
   if(shift>=0)
   {
      if(isCall)
         markerPrice=iLow(Symbol(),PERIOD_M1,shift)-point*3.0;
      else
         markerPrice=iHigh(Symbol(),PERIOD_M1,shift)+point*3.0;
   }

   string base=BOS_SignalObjectBase(signalTime,isCall);
   string arrowName=base+"_ARROW";
   string textName=base+"_TEXT";

   color signalColor=(isCall?clrDodgerBlue:clrOrangeRed);
   string stateText="PENDING";

   if(status==1)
   {
      stateText=(won?"WIN":"LOSS");
      signalColor=(won?clrLimeGreen:clrTomato);
   }

   string side=(isCall?"CALL":"PUT");
   string label=side+" | Exp "+
                TimeToString(expiryTime,TIME_MINUTES)+
                " | "+stateText;

   if(ObjectFind(0,arrowName)<0)
      ObjectCreate(0,arrowName,OBJ_ARROW,0,barTime,markerPrice);
   else
      ObjectMove(0,arrowName,0,barTime,markerPrice);

   ObjectSetInteger(0,arrowName,OBJPROP_ARROWCODE,
                    (isCall?233:234));
   ObjectSetInteger(0,arrowName,OBJPROP_COLOR,signalColor);
   ObjectSetInteger(0,arrowName,OBJPROP_WIDTH,2);
   ObjectSetInteger(0,arrowName,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,arrowName,OBJPROP_HIDDEN,true);

   double textPrice=markerPrice+(isCall?-point*8.0:point*8.0);

   if(ObjectFind(0,textName)<0)
      ObjectCreate(0,textName,OBJ_TEXT,0,barTime,textPrice);
   else
      ObjectMove(0,textName,0,barTime,textPrice);

   ObjectSetText(textName,label,8,"Arial",signalColor);
   ObjectSetInteger(0,textName,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,textName,OBJPROP_HIDDEN,true);

   ChartRedraw(0);
}

// Read the persistent pending/completed record and reconstruct its chart mark.
bool BOS_ReadPendingRecord(string fileName,
                           int &status,
                           datetime &signalTime,
                           datetime &expiryTime,
                           double &entryPrice,
                           bool &isCall,
                           int &expiryMinutes,
                           double &exitPrice,
                           bool &won,
                           double &predicted[],
                           double &features[])
{
   int h=FileOpen(fileName,FILE_BIN|FILE_READ);
   if(h==INVALID_HANDLE)
      return false;

   int magic=FileReadInteger(h,INT_VALUE);
   if(magic!=BOS_PENDING_MAGIC)
   {
      FileClose(h);
      BOS_Log("Unsupported pending record format: "+fileName);
      return false;
   }

   status=FileReadInteger(h,INT_VALUE);
   signalTime=(datetime)FileReadDouble(h);
   expiryTime=(datetime)FileReadDouble(h);
   entryPrice=FileReadDouble(h);
   double direction=FileReadDouble(h);
   expiryMinutes=(int)FileReadInteger(h,INT_VALUE);
   exitPrice=FileReadDouble(h);
   int resultValue=FileReadInteger(h,INT_VALUE);

   isCall=(direction>0.0);
   won=(resultValue==1);

   ArrayResize(predicted,BOS_OUTPUTS);
   ArrayResize(features,BOS_INPUTS);

   for(int i=0;i<BOS_OUTPUTS;i++)
      predicted[i]=FileReadDouble(h);

   for(int j=0;j<BOS_INPUTS;j++)
      features[j]=FileReadDouble(h);

   bool valid=(FileSize(h)==2136 &&
               status>=0 && status<=1 &&
               signalTime>0 && expiryTime>signalTime &&
               entryPrice>0.0 && expiryMinutes>=3 &&
               expiryMinutes<=30);

   FileClose(h);
   return valid;
}

bool BOS_WritePendingRecord(string fileName,
                            int status,
                            datetime signalTime,
                            datetime expiryTime,
                            double entryPrice,
                            bool isCall,
                            int expiryMinutes,
                            double exitPrice,
                            int resultValue,
                            double &predicted[],
                            double &features[])
{
   int h=FileOpen(fileName,FILE_BIN|FILE_WRITE);
   if(h==INVALID_HANDLE)
      return false;

   ResetLastError();
   FileWriteInteger(h,BOS_PENDING_MAGIC,INT_VALUE);
   FileWriteInteger(h,status,INT_VALUE);
   FileWriteDouble(h,(double)signalTime);
   FileWriteDouble(h,(double)expiryTime);
   FileWriteDouble(h,entryPrice);
   FileWriteDouble(h,isCall?1.0:-1.0);
   FileWriteInteger(h,expiryMinutes,INT_VALUE);
   FileWriteDouble(h,exitPrice);
   FileWriteInteger(h,resultValue,INT_VALUE);

   for(int i=0;i<BOS_OUTPUTS;i++)
      FileWriteDouble(h,predicted[i]);

   for(int j=0;j<BOS_INPUTS;j++)
      FileWriteDouble(h,features[j]);

   FileFlush(h);
   bool ok=(GetLastError()==0 && FileSize(h)==2136);
   FileClose(h);
   return ok;
}

void BOS_RestoreChartSignals()
{
   string found;
   long search=FileFindFirst(g_pendingPrefix+"*.bin",found);

   if(search<0)
      return;

   do
   {
      int status,expiryMinutes;
      datetime signalTime,expiryTime;
      double entryPrice,exitPrice;
      bool isCall,won;
      double predicted[],features[];

      if(BOS_ReadPendingRecord(found,status,signalTime,expiryTime,
                               entryPrice,isCall,expiryMinutes,
                               exitPrice,won,predicted,features))
      {
         BOS_DrawSignal(signalTime,expiryTime,entryPrice,
                        isCall,status,won,exitPrice);

         if(isCall)
         {
            if(signalTime>g_lastCallSignalTime)
               g_lastCallSignalTime=signalTime;
         }
         else
         {
            if(signalTime>g_lastPutSignalTime)
               g_lastPutSignalTime=signalTime;
         }
      }
   }
   while(FileFindNext(search,found));

   FileFindClose(search);
}

//====================================================================
// Pending signal persistence
//====================================================================
bool BOS_SavePending(datetime signalTime,
                     datetime expiryTime,
                     double entryPrice,
                     bool isCall,
                     int expiryMinutes,
                     double &outputs[],
                     double &features[])
{
   // Reject invalid opportunities before creating any file or chart object.
   if(expiryMinutes<3 || expiryMinutes>30)
      return false;

   if(ArraySize(outputs)!=BOS_OUTPUTS ||
      ArraySize(features)!=BOS_INPUTS)
      return false;

   string name=BOS_PendingFile(signalTime,isCall);

   if(FileIsExist(name))
      return false;

   bool saved=BOS_WritePendingRecord(name,0,signalTime,expiryTime,
                                     entryPrice,isCall,expiryMinutes,
                                     0.0,-1,outputs,features);
   if(!saved)
   {
      BOS_Log("Cannot create pending file: "+name);
      return false;
   }

   BOS_DrawSignal(signalTime,expiryTime,entryPrice,
                  isCall,0,false,0.0);
   return true;
}

//====================================================================
// Process one pending signal.
// Expired outcomes are appended to replay buffer only.
// No training is performed here.
//====================================================================
bool BOS_ProcessOnePending(string fileName)
{
   int status,expiryMinutes;
   datetime signalTime,expiryTime;
   double entryPrice,exitPrice;
   bool isCall,won;
   double predicted[],features[];

   if(!BOS_ReadPendingRecord(fileName,status,signalTime,expiryTime,
                             entryPrice,isCall,expiryMinutes,
                             exitPrice,won,predicted,features))
      return false;

   // Completed records remain on disk and are never appended twice
   // during normal subsequent processing.
   if(status==1)
   {
      BOS_DrawSignal(signalTime,expiryTime,entryPrice,
                     isCall,1,won,exitPrice);
      return false;
   }

   // Never determine an outcome before expiry.
   if(TimeCurrent()<expiryTime)
      return false;

   // expiryTime is aligned to an M1 boundary by signal generation.
   // The candle immediately before that boundary supplies the exit close.
   int shift=iBarShift(Symbol(),PERIOD_M1,expiryTime-1,false);
   if(shift<1)
      return false;

   datetime barOpen=iTime(Symbol(),PERIOD_M1,shift);
   if(barOpen<=0 || barOpen+60<expiryTime)
      return false;

   double actualExit=iClose(Symbol(),PERIOD_M1,shift);
   if(actualExit<=0.0 || !MathIsValidNumber(actualExit))
      return false;

   won=(isCall ? actualExit>entryPrice : actualExit<entryPrice);

   double target[BOS_OUTPUTS];
   for(int k=0;k<BOS_OUTPUTS;k++)
      target[k]=predicted[k];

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

   // Append the realized result first. Keep the pending record if append fails.
   if(!BOS_ReplayAppend(features,target,signalTime-60))
   {
      BOS_Log("Could not append expired outcome. Pending retained: "+
              fileName);
      return false;
   }

   // Persist completion and exit price; this same record drives the chart update.
   if(!BOS_WritePendingRecord(fileName,1,signalTime,expiryTime,
                             entryPrice,isCall,expiryMinutes,
                             actualExit,(won?1:0),predicted,features))
   {
      BOS_Log("WARNING: replay append succeeded but completed state could not be saved: "+
              fileName);
      return false;
   }

   BOS_DrawSignal(signalTime,expiryTime,entryPrice,
                  isCall,1,won,actualExit);

   string side=(isCall?"CALL":"PUT");
   string result=(won?"WIN":"LOSS");

   string report=StringFormat(
      "%s %s %s | expiry=%d min | entry=%s | exit=%s | queued for batch",
      Symbol(),
      side,
      result,
      expiryMinutes,
      DoubleToString(entryPrice,Digits),
      DoubleToString(actualExit,Digits));

   if(LogSignalResults)
      Print(report);

   return true;
}

//====================================================================
// Collect all expired outcomes.
// Returns number of newly appended samples.
//====================================================================
int BOS_ProcessPendingSignals()
{
   string found;
   string files[];

   int total=0;
   int appended=0;

   long search=FileFindFirst(g_pendingPrefix+"*.bin",found);

   if(search<0)
      return 0;

   do
   {
      ArrayResize(files,total+1);
      files[total]=found;
      total++;
   }
   while(FileFindNext(search,found));

   FileFindClose(search);

   for(int i=0;i<total;i++)
   {
      if(BOS_ProcessOnePending(files[i]))
         appended++;
   }

   if(appended>0)
   {
      BOS_Log("Expired outcomes collected="+
              IntegerToString(appended));
   }

   return appended;
}

//====================================================================
// Inference and signal generation
//====================================================================
void BOS_RunInferenceCore()
{
   if(g_ann<0 || !g_initialTrainingComplete)
   {
      BOS_Log("Inference rejected: model is not ready.");
      return;
   }

   if(g_trainingInProgress || g_onlineTraining)
   {
      BOS_Log("Inference rejected: training is active.");
      return;
   }


   double features[];
   string featureError="";

   int featureCount=BF_GetFeaturesDetailed(
      Symbol(),
      1,
      features,
      featureError
   );

   if(featureCount!=BOS_INPUTS)
   {
      BOS_Log("Feature extraction failed: "+featureError);
      return;
   }

   double outputs[BOS_OUTPUTS];

   ArrayInitialize(outputs,0.0);

   bool predictResult=BM_Predict(g_ann,features,outputs);

   if(!predictResult || ArraySize(outputs)!=BOS_OUTPUTS)
   {
      BOS_Log("FANN inference failed or invalid output size.");
      return;
   }

for(int i=0;i<BOS_OUTPUTS;i++)
{
   if(!MathIsValidNumber(outputs[i]))
   {
      BOS_Log("FANN returned invalid output at index "+
              IntegerToString(i));
      return;
   }
}

   int callExpiry=BM_ExpiryFromOutput(outputs[0]);
   int putExpiry=BM_ExpiryFromOutput(outputs[2]);

   double callConfidence=outputs[1]*100.0;
   double putConfidence=outputs[3]*100.0;

   double entry=iClose(Symbol(),PERIOD_M1,1);

   datetime signalTime=iTime(Symbol(),PERIOD_M1,1)+60;

   if(entry<=0.0 || signalTime<=0)
      return;

   // A CALL signal is valid only when both its expiry and confidence
   // outputs identify an actual opportunity. Otherwise do nothing:
   // no pending file, chart object, alert or push notification.
   if(callExpiry>=3 && callExpiry<=30 &&
      callConfidence>=MinCallConfidence &&
      signalTime!=g_lastCallSignalTime)
   {
      datetime expiryTime=signalTime+callExpiry*60;

      if(BOS_SavePending(signalTime,
                         expiryTime,
                         entry,
                         true,
                         callExpiry,
                         outputs,
                         features))
      {
         g_lastCallSignalTime=signalTime;

         BOS_Notify(StringFormat(
            "%s | CALL | expiry %d min | confidence %.1f%% | reference %s",
            Symbol(),
            callExpiry,
            callConfidence,
            DoubleToString(entry,Digits)));
      }
   }

   // A PUT signal is valid only when both its expiry and confidence
   // outputs identify an actual opportunity. Otherwise do nothing.
   if(putExpiry>=3 && putExpiry<=30 &&
      putConfidence>=MinPutConfidence &&
      signalTime!=g_lastPutSignalTime)
   {
      datetime expiryTime=signalTime+putExpiry*60;

      if(BOS_SavePending(signalTime,
                         expiryTime,
                         entry,
                         false,
                         putExpiry,
                         outputs,
                         features))
      {
         g_lastPutSignalTime=signalTime;

         BOS_Notify(StringFormat(
            "%s | PUT | expiry %d min | confidence %.1f%% | reference %s",
            Symbol(),
            putExpiry,
            putConfidence,
            DoubleToString(entry,Digits)));
      }
   }
}

// Public inference entry point. The manual trigger is locked for the full
// analysis interval; automatic deadlines remain pending in the scheduler.
void BOS_RunInference()
{
   if(g_ann<0 || !g_initialTrainingComplete ||
      g_trainingInProgress || g_onlineTraining || g_inferenceRunning)
   {
      BOS_Log("Inference request rejected: model busy or unavailable.");
      return;
   }

   g_inferenceRunning=true;
   BOS_UpdateManualButton();

   BOS_RunInferenceCore();

   g_inferenceRunning=false;
   BOS_UpdateManualButton();
}

//====================================================================
// M1 scheduler
//====================================================================
int BOS_AutoIntervalSeconds()
{
   if(AutoRunEveryNBars<=0)
      return 0;

   return AutoRunEveryNBars*60;
}

void BOS_InitializeAutoSchedule()
{
   datetime currentM1Open=iTime(Symbol(),PERIOD_M1,0);

   if(currentM1Open<=0)
      currentM1Open=TimeCurrent()-(TimeCurrent()%60);

   g_lastM1BarOpen=currentM1Open;

   // First automatic execution occurs after N newly closed M1 bars.
   g_nextAutoDue=currentM1Open+
                  BOS_AutoIntervalSeconds();
}

void BOS_AdvanceAutoSchedule(datetime now)
{
   int interval=BOS_AutoIntervalSeconds();

   if(interval<=0)
   {
      g_nextAutoDue=0;
      return;
   }

   if(g_nextAutoDue<=0)
   {
      g_nextAutoDue=now+interval;
      return;
   }

   // Move to the next future deadline.
   // Missed deadlines are discarded, never queued.
   while(g_nextAutoDue<=now)
      g_nextAutoDue+=interval;
}

bool BOS_AutoDeadlineExpired(datetime now)
{
   if(!g_autoEnabled || AutoRunEveryNBars<=0 ||
      g_nextAutoDue<=0)
      return false;

   return (now>=g_nextAutoDue);
}

bool BOS_AutoDeadlineStillValid(datetime now)
{
   if(g_nextAutoDue<=0)
      return false;

   int grace=BOS_AutoIntervalSeconds()/2;

   return (now<=g_nextAutoDue+grace);
}

//====================================================================
// Main M1 event processing
//====================================================================
void BOS_OnNewM1Bar()
{
   datetime currentOpen=iTime(Symbol(),PERIOD_M1,0);
   if(currentOpen<=0)
      return;

   // Outcome collection and replay training are performed once per new M1 bar.
   if(currentOpen!=g_lastM1BarOpen)
   {
      g_lastM1BarOpen=currentOpen;

      int collected=BOS_ProcessPendingSignals();

      if(collected>0)
      {
         bool trained=BOS_TrainReplayBatch();

         if(!trained)
            BOS_Log("Online batch training did not complete successfully.");
      }
   }

   // IMPORTANT: inspect the Auto deadline on EVERY tick, not only on a new
   // M1 bar. This allows a deferred trigger to fire as soon as a blocking
   // analysis/training operation finishes, provided its grace window remains.
   if(!g_autoEnabled || AutoRunEveryNBars<=0)
      return;

   datetime now=TimeCurrent();
   if(!BOS_AutoDeadlineExpired(now))
      return;

   datetime due=g_nextAutoDue;
   int grace=BOS_AutoIntervalSeconds()/2;
   bool deadlineValid=(now<=due+grace);

   if(g_trainingInProgress || g_onlineTraining || g_inferenceRunning)
   {
      if(deadlineValid)
      {
         // Keep the same due time; the next tick checks again.
         return;
      }

      BOS_AdvanceAutoSchedule(now);
      BOS_Log("Auto trigger cancelled: model remained busy beyond grace window.");
      return;
   }

   // Consume this deadline exactly once.
   BOS_AdvanceAutoSchedule(now);

   if(deadlineValid)
   {
      BOS_Log("Automatic M1 trigger fired.");
      BOS_RunInference();
   }
   else
   {
      BOS_Log("Automatic trigger cancelled: grace deadline expired.");
   }
}

//====================================================================
// Initialization
//====================================================================
int OnInit()
{
   if(AutoRunEveryNBars<0 ||
      MinCallConfidence<0.0 || MinCallConfidence>100.0 ||
      MinPutConfidence<0.0 || MinPutConfidence>100.0 ||
      InitialEpochs<1 ||
      DesiredTrainingMSE<=0.0 ||
      MinFavorablePoints<0.0 ||
      ReplayCapacity<10 ||
      ReplayCapacity>5000 ||
      OnlineReplayEpochs<1)
   {
      Print("Invalid input parameters.");
      return INIT_PARAMETERS_INCORRECT;
   }

   BOS_InitFileNames();

   BOS_Log("==================================================");
   BOS_Log("Binary Opportunity Expert 2.25 starting.");
   BOS_Log("Symbol="+Symbol());
   BOS_Log("Chart timeframe="+IntegerToString(Period()));
   BOS_Log("Trigger timeframe=M1");
   BOS_Log("==================================================");

   // Both triggers are disabled until model initialization succeeds.
   g_autoEnabled=false;
   g_initialTrainingComplete=false;

   BOS_CreateButtons();

   // Lock both triggers throughout initial model loading/training.
   g_trainingInProgress=true;
   BOS_UpdateAutoButton();
   BOS_UpdateManualButton();

   // Model file is checked only here.
   bool modelReady=BOS_EnsureModel();

   g_trainingInProgress=false;

   if(!modelReady)
   {
      BOS_UpdateAutoButton();
      BOS_UpdateManualButton();
      BOS_Log("Model initialization failed.");
      return INIT_FAILED;
   }

   g_initialTrainingComplete=true;

   // Rebuild all pending and completed signal marks from local MT4 files.
   BOS_RestoreChartSignals();

   g_autoEnabled=(AutoTriggerInitiallyOn &&
                  AutoRunEveryNBars>0);

   BOS_InitializeAutoSchedule();

   BOS_UpdateAutoButton();
   BOS_UpdateManualButton();

   Print("Binary Opportunity initialized.");
   Print("Symbol=",Symbol(),
         " Model=",g_modelFile,
         " Architecture=256-128-64-32-16-8-4",
         " AutoEveryM1Bars=",AutoRunEveryNBars,
         " AutoEnabled=",g_autoEnabled);

   return INIT_SUCCEEDED;
}

//====================================================================
// Deinitialization
//====================================================================
void OnDeinit(const int reason)
{
   BOS_Log("OnDeinit. reason="+IntegerToString(reason));

   ObjectDelete(0,BOS_AUTO_BUTTON);
   ObjectDelete(0,BOS_RUN_BUTTON);

   if(g_ann>=0)
   {
      int result=f2M_destroy(g_ann);

      BOS_LogReturn("f2M_destroy",result);

      g_ann=-1;
   }
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   //==================================================
   // AUTO TRIGGER BUTTON
   //==================================================
   if(sparam == BOS_AUTO_BUTTON)
   {
      // Auto is unavailable during initial training.
      // It remains available during inference
      // and online/replay training.
      if(!g_initialTrainingComplete ||
         (g_trainingInProgress && !g_onlineTraining))
      {
         Print("Auto trigger unavailable during initial model initialization/training.");

         BOS_UpdateAutoButton();
         return;
      }

      // Toggle automatic trigger process only.
      // No direct inference execution here.
      g_autoEnabled = !g_autoEnabled;

      if(g_autoEnabled)
      {
         BOS_InitializeAutoSchedule();
         Print("Automatic trigger ENABLED.");
      }
      else
      {
         Print("Automatic trigger DISABLED.");
      }

      BOS_UpdateAutoButton();
      return;
   }

   //==================================================
   // MANUAL TRIGGER BUTTON
   //==================================================
   if(sparam == BOS_RUN_BUTTON)
   {
      // Manual trigger is unavailable during:
      // Initial training, online training and inference.
      if(!g_initialTrainingComplete ||
         g_trainingInProgress ||
         g_inferenceRunning)
      {
         Print("Manual trigger unavailable: model is busy.");

         BOS_UpdateManualButton();
         return;
      }

      // Execute manual inference.
      BOS_RunInference();

      BOS_UpdateManualButton();
      return;
   }
}

//====================================================================
// Tick handler
//====================================================================
void OnTick()
{
   if(g_ann<0 || !g_initialTrainingComplete)
      return;

   // Outcome evaluation and trigger scheduling are based on M1,
   // regardless of the chart timeframe.
   BOS_OnNewM1Bar();
}
