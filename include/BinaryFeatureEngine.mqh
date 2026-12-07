#ifndef __BINARY_FEATURE_ENGINE_MQH__
#define __BINARY_FEATURE_ENGINE_MQH__
#property strict

#include <TechnicalAnalysisEngine.mqh>
#include <CandlePsychologyEngine.mqh>

#define BF_VERSION "1.0"
#define BF_FEATURES 256
#define BF_BASE_TF PERIOD_M1

// The first 160 values are the two supplied engines, unchanged:
// 0..63   = TA on M1
// 64..159 = Candle Psychology on M1
// The remaining 96 values are TA features 0..31 on completed M5/M15/M30 bars.
// Higher-timeframe bars are explicitly forced to be closed as of the M1 sample close.

int BF_CompletedShift(string symbol,int higherTF,datetime baseCloseTime)
{
   int s=iBarShift(symbol,higherTF,baseCloseTime-1,false);
   if(s<0) return -1;
   datetime barOpen=iTime(symbol,higherTF,s);
   int seconds=PeriodSeconds((ENUM_TIMEFRAMES)higherTF);
   if(seconds<=0 || barOpen<=0) return -1;
   if(barOpen+seconds>baseCloseTime)
      s++;
   if(s<1) return -1;
   return s;
}

int BF_GetFeatures(string symbol,int baseShift,double &out[])
{
   ArrayResize(out,0);
   if(baseShift<1) return -1;
   datetime baseOpen=iTime(symbol,BF_BASE_TF,baseShift);
   if(baseOpen<=0) return -1;
   datetime baseClose=baseOpen+60;

   double ta[];
   double cp[];
   int nTA=TA_GetFeatures(symbol,BF_BASE_TF,baseShift,ta);
   if(nTA!=64) return -1;
   int nCP=CPY_GetFeatures(symbol,BF_BASE_TF,baseShift,cp);
   if(nCP!=96) return -1;

   ArrayResize(out,BF_FEATURES);
   int k=0;
   for(int i=0;i<64;i++) out[k++]=ta[i];
   for(int j=0;j<96;j++) out[k++]=cp[j];

   int tfs[3];
   tfs[0]=PERIOD_M5;
   tfs[1]=PERIOD_M15;
   tfs[2]=PERIOD_M30;

   for(int t=0;t<3;t++)
   {
      int hs=BF_CompletedShift(symbol,tfs[t],baseClose);
      if(hs<1)
      {
         ArrayResize(out,0);
         return -1;
      }
      double hta[];
      int hn=TA_GetFeatures(symbol,tfs[t],hs,hta);
      if(hn!=64)
      {
         ArrayResize(out,0);
         return -1;
      }
      for(int f=0;f<32;f++) out[k++]=hta[f];
   }

   if(k!=BF_FEATURES)
   {
      ArrayResize(out,0);
      return -1;
   }
   for(int z=0;z<BF_FEATURES;z++)
   {
      if(!MathIsValidNumber(out[z]))
      {
         ArrayResize(out,0);
         return -1;
      }
   }
   return BF_FEATURES;
}

string BF_GetVersion(){ return BF_VERSION; }
#endif
