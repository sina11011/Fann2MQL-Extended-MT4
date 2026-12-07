
#ifndef __BINARY_FEATURE_ENGINE_MQH__
#define __BINARY_FEATURE_ENGINE_MQH__

#property strict

#include <TechnicalAnalysisEngine.mqh>
#include <CandlePsychologyEngine.mqh>

#define BF_VERSION       "1.1"
#define BF_FEATURES      256
#define BF_BASE_TF       PERIOD_M1
#define BF_TA_FEATURES   64
#define BF_CPY_FEATURES  96

//==============================================================
// ERROR HANDLING
//==============================================================

void BF_SetError(string &error,string stage,string message)
{
   error=StringFormat("[BF:%s] %s",stage,message);
}

//==============================================================
// TIMEFRAME UTILITIES
//==============================================================

// Returns the latest fully completed higher-timeframe candle
// that was already closed at the M1 sample close time.

int BF_CompletedShiftDetailed(
   string symbol,
   int higherTF,
   datetime baseCloseTime,
   string &error
)
{
   error="";

   int seconds=PeriodSeconds((ENUM_TIMEFRAMES)higherTF);
   if(seconds<=0)
   {
      BF_SetError(error,"TIMEFRAME",
         StringFormat("Invalid timeframe=%d",higherTF));
      return(-1);
   }

   int bars=iBars(symbol,higherTF);
   if(bars<=1)
   {
      BF_SetError(error,"HISTORY",
         StringFormat("Insufficient bars. TF=%d bars=%d",higherTF,bars));
      return(-1);
   }

   // Locate the HTF candle containing the final second of the M1 sample.
   // The -1 is intentional: a candle closing exactly at baseCloseTime
   // must be eligible, while a candle opening at that instant is not.
   int s=iBarShift(symbol,higherTF,baseCloseTime-1,false);

   if(s<0)
   {
      BF_SetError(error,"BAR_SHIFT",
         StringFormat("iBarShift failed. TF=%d sampleClose=%s bars=%d",
            higherTF,
            TimeToString(baseCloseTime,TIME_DATE|TIME_SECONDS),
            bars));
      return(-1);
   }

   datetime barOpen=iTime(symbol,higherTF,s);
   if(barOpen<=0)
   {
      BF_SetError(error,"BAR_TIME",
         StringFormat("Invalid iTime. TF=%d shift=%d",higherTF,s));
      return(-1);
   }

   datetime barClose=barOpen+seconds;

   // If the located bar is still forming at the sample close,
   // use the immediately preceding completed HTF bar.
   if(barClose>baseCloseTime)
      s++;

   if(s<1 || s>=bars)
   {
      BF_SetError(error,"CLOSED_BAR",
         StringFormat("No completed candle available. TF=%d shift=%d bars=%d",
            higherTF,s,bars));
      return(-1);
   }

   datetime selectedOpen=iTime(symbol,higherTF,s);
   if(selectedOpen<=0 || selectedOpen+seconds>baseCloseTime)
   {
      BF_SetError(error,"CANDLE_ALIGNMENT",
         StringFormat("Selected HTF candle is not closed at sample time. TF=%d shift=%d sampleClose=%s",
            higherTF,s,
            TimeToString(baseCloseTime,TIME_DATE|TIME_SECONDS)));
      return(-1);
   }

   return(s);
}

// Backward-compatible version.

int BF_CompletedShift(
   string symbol,
   int higherTF,
   datetime baseCloseTime
)
{
   string error="";
   return BF_CompletedShiftDetailed(
      symbol,higherTF,baseCloseTime,error
   );
}

//==============================================================
// HISTORY VALIDATION
//==============================================================

bool BF_CheckTAHistory(
   string symbol,
   int timeframe,
   int shift,
   string &error
)
{
   int bars=iBars(symbol,timeframe);

   if(shift<1)
   {
      BF_SetError(error,"TA_SHIFT",
         StringFormat("Invalid shift=%d TF=%d",shift,timeframe));
      return(false);
   }

   // TA_GetFeatures requires bars >= shift + 100.

   if(bars<shift+100)
   {
      BF_SetError(error,"TA_HISTORY",
         StringFormat(
            "Insufficient history. TF=%d shift=%d bars=%d required=%d",
            timeframe,shift,bars,shift+100
         ));
      return(false);
   }

   datetime barTime=iTime(symbol,timeframe,shift);

   if(barTime<=0)
   {
      BF_SetError(error,"TA_BAR_TIME",
         StringFormat(
            "Invalid candle time. TF=%d shift=%d",
            timeframe,shift
         ));
      return(false);
   }

   double high=iHigh(symbol,timeframe,shift);
   double low=iLow(symbol,timeframe,shift);
   double open=iOpen(symbol,timeframe,shift);
   double close=iClose(symbol,timeframe,shift);

   if(high<=0 || low<=0 || open<=0 || close<=0 || high<=low)
   {
      BF_SetError(error,"TA_OHLC",
         StringFormat(
            "Invalid OHLC. TF=%d shift=%d O=%G H=%G L=%G C=%G",
            timeframe,shift,open,high,low,close
         ));
      return(false);
   }

   double atr=iATR(symbol,timeframe,14,shift);

   if(!MathIsValidNumber(atr) || atr<=TA_EPSILON)
   {
      BF_SetError(error,"TA_ATR",
         StringFormat(
            "Invalid ATR. TF=%d shift=%d ATR=%G",
            timeframe,shift,atr
         ));
      return(false);
   }

   return(true);
}

//==============================================================
// CANDLE PSYCHOLOGY HISTORY VALIDATION
//==============================================================

bool BF_CheckCPYHistory(
   string symbol,
   int timeframe,
   int shift,
   string &error
)
{
   int bars=iBars(symbol,timeframe);

   if(shift<1)
   {
      BF_SetError(error,"CPY_SHIFT",
         StringFormat("Invalid shift=%d TF=%d",shift,timeframe));
      return(false);
   }

   // CPY uses a 20-candle window and ATR(14).
   // The engine's minimum requirement is shift + 39 bars.

   int required=shift+CPY_HISTORY+CPY_ATR_PERIOD+5;

   if(bars<required)
   {
      BF_SetError(error,"CPY_HISTORY",
         StringFormat(
            "Insufficient history. TF=%d shift=%d bars=%d required=%d",
            timeframe,shift,bars,required
         ));
      return(false);
   }

   for(int i=0;i<CPY_HISTORY;i++)
   {
      int s=shift+i;

      datetime candleTime=iTime(symbol,timeframe,s);

      if(candleTime<=0)
      {
         BF_SetError(error,"CPY_BAR_TIME",
            StringFormat(
               "Invalid candle time. TF=%d shift=%d",
               timeframe,s
            ));
         return(false);
      }

      double high=iHigh(symbol,timeframe,s);
      double low=iLow(symbol,timeframe,s);
      double open=iOpen(symbol,timeframe,s);
      double close=iClose(symbol,timeframe,s);

      if(high<=0 || low<=0 ||
         open<=0 || close<=0 || high<low)
      {
         BF_SetError(error,"CPY_OHLC",
            StringFormat(
               "Invalid OHLC. TF=%d shift=%d O=%G H=%G L=%G C=%G",
               timeframe,s,open,high,low,close
            ));
         return(false);
      }

      double atr=iATR(symbol,timeframe,CPY_ATR_PERIOD,s);

      if(!MathIsValidNumber(atr) || atr<=CPY_EPSILON)
      {
         BF_SetError(error,"CPY_ATR",
            StringFormat(
               "Invalid ATR. TF=%d shift=%d ATR=%G",
               timeframe,s,atr
            ));
         return(false);
      }
   }

   return(true);
}

//==============================================================
// DETAILED FEATURE EXTRACTION
//
// Feature layout:
//
// 0..63     : Technical Analysis M1
// 64..159   : Candle Psychology M1
// 160..191  : Technical Analysis M5  (features 0..31)
// 192..223  : Technical Analysis M15 (features 0..31)
// 224..255  : Technical Analysis M30 (features 0..31)
//
// Total = 256
//==============================================================

int BF_GetFeaturesDetailed(
   string symbol,
   int baseShift,
   double &out[],
   string &error
)
{
   ArrayResize(out,0);
   error="";

   if(StringLen(symbol)<=0)
   {
      BF_SetError(error,"SYMBOL","Empty symbol.");
      return(-1);
   }

   if(baseShift<1)
   {
      BF_SetError(error,"BASE_SHIFT",
         StringFormat("Invalid M1 shift=%d",baseShift));
      return(-1);
   }

   //===========================================================
   // M1 SAMPLE TIME
   //===========================================================

   int m1Bars=iBars(symbol,BF_BASE_TF);

   if(m1Bars<baseShift+100)
   {
      BF_SetError(error,"M1_HISTORY",
         StringFormat(
            "Insufficient M1 history. shift=%d bars=%d required=%d",
            baseShift,m1Bars,baseShift+100
         ));
      return(-1);
   }

   datetime baseOpen=iTime(symbol,BF_BASE_TF,baseShift);

   if(baseOpen<=0)
   {
      BF_SetError(error,"M1_TIME",
         StringFormat("Invalid M1 candle time. shift=%d",baseShift));
      return(-1);
   }

   datetime baseClose=baseOpen+60;

   //===========================================================
   // M1 TECHNICAL ANALYSIS
   //===========================================================

   if(!BF_CheckTAHistory(
      symbol,BF_BASE_TF,baseShift,error))
      return(-1);

   double ta[];

   int nTA=TA_GetFeatures(
      symbol,BF_BASE_TF,baseShift,ta
   );

   if(nTA!=BF_TA_FEATURES)
   {
      BF_SetError(error,"M1_TA",
         StringFormat(
            "TA_GetFeatures returned %d; expected %d. TF=%d shift=%d bars=%d",
            nTA,BF_TA_FEATURES,BF_BASE_TF,
            baseShift,m1Bars
         ));
      return(-1);
   }

   //===========================================================
   // M1 CANDLE PSYCHOLOGY
   //===========================================================

   if(!BF_CheckCPYHistory(
      symbol,BF_BASE_TF,baseShift,error))
      return(-1);

   double cp[];

   int nCP=CPY_GetFeatures(
      symbol,BF_BASE_TF,baseShift,cp
   );

   if(nCP!=BF_CPY_FEATURES)
   {
      BF_SetError(error,"M1_CPY",
         StringFormat(
            "CPY_GetFeatures returned %d; expected %d. TF=%d shift=%d bars=%d",
            nCP,BF_CPY_FEATURES,BF_BASE_TF,
            baseShift,m1Bars
         ));
      return(-1);
   }

   //===========================================================
   // ALLOCATE OUTPUT
   //===========================================================

   if(ArrayResize(out,BF_FEATURES)!=BF_FEATURES)
   {
      BF_SetError(error,"ALLOCATE",
         "Could not allocate 256 feature values.");
      return(-1);
   }

   int k=0;

   for(int i=0;i<BF_TA_FEATURES;i++)
      out[k++]=ta[i];

   for(int j=0;j<BF_CPY_FEATURES;j++)
      out[k++]=cp[j];

   //===========================================================
   // HIGHER TIMEFRAMES
   //===========================================================

   int tfs[3];

   tfs[0]=PERIOD_M5;
   tfs[1]=PERIOD_M15;
   tfs[2]=PERIOD_M30;

   for(int t=0;t<3;t++)
   {
      int tf=tfs[t];

      string stageError="";

      int hs=BF_CompletedShiftDetailed(
         symbol,tf,baseClose,stageError
      );

      if(hs<1)
      {
         BF_SetError(error,
            StringFormat("HTF_%d",tf),stageError);
         ArrayResize(out,0);
         return(-1);
      }

      if(!BF_CheckTAHistory(
         symbol,tf,hs,stageError))
      {
         BF_SetError(error,
            StringFormat("HTF_%d",tf),stageError);
         ArrayResize(out,0);
         return(-1);
      }

      double hta[];

      int hn=TA_GetFeatures(
         symbol,tf,hs,hta
      );

      if(hn!=BF_TA_FEATURES)
      {
         BF_SetError(error,
            StringFormat("HTF_%d",tf),
            StringFormat(
               "TA_GetFeatures returned %d; expected %d. shift=%d bars=%d",
               hn,BF_TA_FEATURES,hs,iBars(symbol,tf)
            ));

         ArrayResize(out,0);
         return(-1);
      }

      // Only first 32 TA features are used on higher TFs.

      for(int f=0;f<32;f++)
         out[k++]=hta[f];
   }

   //===========================================================
   // FINAL VALIDATION
   //===========================================================

   if(k!=BF_FEATURES || ArraySize(out)!=BF_FEATURES)
   {
      BF_SetError(error,"FEATURE_COUNT",
         StringFormat(
            "Feature count mismatch. k=%d arraySize=%d expected=%d",
            k,ArraySize(out),BF_FEATURES
         ));

      ArrayResize(out,0);
      return(-1);
   }

   for(int z=0;z<BF_FEATURES;z++)
   {
      if(!MathIsValidNumber(out[z]))
      {
         BF_SetError(error,"INVALID_VALUE",
            StringFormat(
               "Non-finite feature. index=%d value=%G",
               z,out[z]
            ));

         ArrayResize(out,0);
         return(-1);
      }
   }

   return(BF_FEATURES);
}

//==============================================================
// BACKWARD-COMPATIBLE INTERFACE
//==============================================================

int BF_GetFeatures(
   string symbol,
   int baseShift,
   double &out[]
)
{
   string error="";

   return BF_GetFeaturesDetailed(
      symbol,baseShift,out,error
   );
}

//==============================================================
// VERSION
//==============================================================

string BF_GetVersion()
{
   return(BF_VERSION);
}

#endif
