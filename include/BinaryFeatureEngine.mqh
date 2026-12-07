
#ifndef __BINARY_FEATURE_ENGINE_MQH__
#define __BINARY_FEATURE_ENGINE_MQH__

#property strict

#include <TechnicalAnalysisEngine.mqh>
#include <CandlePsychologyEngine.mqh>

#define BF_VERSION       "1.2"
#define BF_FEATURES      256
#define BF_BASE_TF       PERIOD_M1
#define BF_TA_FEATURES   72
#define BF_CPY_FEATURES  104

//==============================================================
// ERROR HANDLING
//==============================================================

void BF_SetError(string &error,string stage,string message)
{
   error=StringFormat("[BF:%s] %s",stage,message);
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
// M1-only feature layout:
// 0..71    : Technical Analysis M1
// 72..175  : Candle Psychology M1
// 176..255 : Reserved neutral inputs (zero)
//
// No higher-timeframe data is read by this engine.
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
         "Could not allocate feature vector.");
      return(-1);
   }

   int k=0;

   for(int i=0;i<BF_TA_FEATURES;i++)
      out[k++]=ta[i];

   for(int j=0;j<BF_CPY_FEATURES;j++)
      out[k++]=cp[j];

   //===========================================================
   // RESERVED INPUTS
   // Keep the fixed 256-input network interface. Unused inputs
   // remain neutral (zero); no other timeframe is queried.
   //===========================================================

   while(k<BF_FEATURES)
      out[k++]=0.0;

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
