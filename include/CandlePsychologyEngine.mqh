
#ifndef __CANDLE_PSYCHOLOGY_ENGINE_MQH__
#define __CANDLE_PSYCHOLOGY_ENGINE_MQH__

//+------------------------------------------------------------------+
//| CandlePsychologyEngine.mqh                                       |
//| Version 1.0                                                      |
//| Platform: MetaTrader 4 / MQL4                                    |
//|                                                                  |
//| Extracts candle psychology features from CLOSED candles.         |
//|                                                                  |
//| Main function:                                                   |
//| CPY_GetFeatures(symbol,timeframe,shift,features[])               |
//|                                                                  |
//| shift=1 means the most recently closed candle.                   |
//+------------------------------------------------------------------+

#define CPY_VERSION             "1.1"
#define CPY_HISTORY              20
#define CPY_ATR_PERIOD           14
#define CPY_EPSILON              0.0000000001

//+------------------------------------------------------------------+
//| Basic mathematical helpers                                       |
//+------------------------------------------------------------------+

double CPY_Clip(double value,double minimum,double maximum)
{
   return(MathMax(minimum,MathMin(maximum,value)));
}
//+------------------------------------------------------------------+
double CPY_N(double value)
{
   return(CPY_Clip(value,0.0,1.0));
}
//+------------------------------------------------------------------+
double CPY_S(double value)
{
   return(CPY_Clip(value,-1.0,1.0));
}
//+------------------------------------------------------------------+
double CPY_Ratio(double numerator,double denominator)
{
   if(MathAbs(denominator)<CPY_EPSILON)
      return(0.0);

   return(numerator/denominator);
}
//+------------------------------------------------------------------+
double CPY_SafeATR(string symbol,int timeframe,int shift)
{
   double value=iATR(symbol,timeframe,CPY_ATR_PERIOD,shift);

   if(value<=0.0 || value==EMPTY_VALUE)
      return(0.0);

   return(value);
}
//+------------------------------------------------------------------+
void CPY_Add(double &features[],int &count,double value)
{
   ArrayResize(features,count+1);
   features[count]=value;
   count++;
}
//+------------------------------------------------------------------+
double CPY_Body(double o,double c)
{
   return(MathAbs(c-o));
}
//+------------------------------------------------------------------+
double CPY_Range(double h,double l)
{
   return(MathMax(0.0,h-l));
}
//+------------------------------------------------------------------+
double CPY_UpperWick(double o,double h,double c)
{
   return(MathMax(0.0,h-MathMax(o,c)));
}
//+------------------------------------------------------------------+
double CPY_LowerWick(double o,double l,double c)
{
   return(MathMax(0.0,MathMin(o,c)-l));
}
//+------------------------------------------------------------------+
double CPY_CLV(double o,double h,double l,double c)
{
   double range=h-l;

   if(range<=CPY_EPSILON)
      return(0.5);

   return(CPY_N((c-l)/range));
}
//+------------------------------------------------------------------+
int CPY_Direction(double o,double c)
{
   if(c>o) return(1);
   if(c<o) return(-1);

   return(0);
}
//+------------------------------------------------------------------+
double CPY_BodyATR(double o,double c,double atr)
{
   return(CPY_Ratio(MathAbs(c-o),atr+CPY_EPSILON));
}
//+------------------------------------------------------------------+
double CPY_RangeATR(double h,double l,double atr)
{
   return(CPY_Ratio(h-l,atr+CPY_EPSILON));
}
//+------------------------------------------------------------------+
double CPY_UpperRatio(double o,double h,double l,double c)
{
   return(CPY_N(CPY_Ratio(CPY_UpperWick(o,h,c),
                          CPY_Range(h,l)+CPY_EPSILON)));
}
//+------------------------------------------------------------------+
double CPY_LowerRatio(double o,double h,double l,double c)
{
   return(CPY_N(CPY_Ratio(CPY_LowerWick(o,l,c),
                          CPY_Range(h,l)+CPY_EPSILON)));
}
//+------------------------------------------------------------------+
double CPY_BodyRatio(double o,double h,double l,double c)
{
   return(CPY_N(CPY_Ratio(CPY_Body(o,c),
                          CPY_Range(h,l)+CPY_EPSILON)));
}

//+------------------------------------------------------------------+
//| Pattern helper functions                                         |
//+------------------------------------------------------------------+

double CPY_DojiScore(double o,double h,double l,double c)
{
   double bodyRatio=CPY_BodyRatio(o,h,l,c);

   return(CPY_N((0.10-bodyRatio)/0.10));
}
//+------------------------------------------------------------------+
double CPY_SpinningTopScore(double o,double h,double l,double c)
{
   double body=CPY_BodyRatio(o,h,l,c);
   double upper=CPY_UpperRatio(o,h,l,c);
   double lower=CPY_LowerRatio(o,h,l,c);

   double smallBody=CPY_N((0.45-body)/0.45);
   double balancedWicks=1.0-CPY_N(MathAbs(upper-lower)/0.50);

   return(smallBody*balancedWicks);
}
//+------------------------------------------------------------------+
double CPY_MarubozuBullScore(double o,double h,double l,double c)
{
   double body=CPY_BodyRatio(o,h,l,c);
   double clv=CPY_CLV(o,h,l,c);

   return(CPY_N((body-0.75)/0.25)*CPY_N((clv-0.5)/0.5));
}
//+------------------------------------------------------------------+
double CPY_MarubozuBearScore(double o,double h,double l,double c)
{
   double body=CPY_BodyRatio(o,h,l,c);
   double clv=CPY_CLV(o,h,l,c);

   return(CPY_N((body-0.75)/0.25)*CPY_N((0.5-clv)/0.5));
}
//+------------------------------------------------------------------+
double CPY_HammerGeometry(double o,double h,double l,double c)
{
   double body=CPY_Body(o,c);
   double range=CPY_Range(h,l);

   if(range<=CPY_EPSILON)
      return(0.0);

   double lower=CPY_LowerWick(o,l,c);
   double upper=CPY_UpperWick(o,h,c);

   double lowerFactor=CPY_N(CPY_Ratio(lower,2.0*(body+CPY_EPSILON)));
   double upperFactor=CPY_N((0.35-CPY_Ratio(upper,range))/0.35);
   double bodyFactor=CPY_N((0.50-CPY_Ratio(body,range))/0.50);

   return(lowerFactor*upperFactor*bodyFactor);
}
//+------------------------------------------------------------------+
double CPY_ShootingStarGeometry(double o,double h,double l,double c)
{
   double body=CPY_Body(o,c);
   double range=CPY_Range(h,l);

   if(range<=CPY_EPSILON)
      return(0.0);

   double upper=CPY_UpperWick(o,h,c);
   double lower=CPY_LowerWick(o,l,c);

   double upperFactor=CPY_N(CPY_Ratio(upper,2.0*(body+CPY_EPSILON)));
   double lowerFactor=CPY_N((0.35-CPY_Ratio(lower,range))/0.35);
   double bodyFactor=CPY_N((0.50-CPY_Ratio(body,range))/0.50);

   return(upperFactor*lowerFactor*bodyFactor);
}
//+------------------------------------------------------------------+
double CPY_BullEngulfScore(
   double o0,double h0,double l0,double c0,
   double o1,double h1,double l1,double c1)
{
   if(!(c0>o0 && c1<o1 && o0<=c1 && c0>=o1))
      return(0.0);

   double ratio=CPY_Ratio(CPY_Body(o0,c0),
                          CPY_Body(o1,c1)+CPY_EPSILON);

   return(CPY_N(ratio/2.0));
}
//+------------------------------------------------------------------+
double CPY_BearEngulfScore(
   double o0,double h0,double l0,double c0,
   double o1,double h1,double l1,double c1)
{
   if(!(c0<o0 && c1>o1 && o0>=c1 && c0<=o1))
      return(0.0);

   double ratio=CPY_Ratio(CPY_Body(o0,c0),
                          CPY_Body(o1,c1)+CPY_EPSILON);

   return(CPY_N(ratio/2.0));
}
//+------------------------------------------------------------------+
double CPY_HaramiBullScore(
   double o0,double c0,double o1,double c1)
{
   if(!(c1<o1 && c0>o0))
      return(0.0);

   double currentHigh=MathMax(o0,c0);
   double currentLow=MathMin(o0,c0);
   double previousHigh=MathMax(o1,c1);
   double previousLow=MathMin(o1,c1);

   if(currentHigh>=previousHigh || currentLow<=previousLow)
      return(0.0);

   return(CPY_N(CPY_Ratio(CPY_Body(o0,c0),
                          CPY_Body(o1,c1)+CPY_EPSILON)));
}
//+------------------------------------------------------------------+
double CPY_HaramiBearScore(
   double o0,double c0,double o1,double c1)
{
   if(!(c1>o1 && c0<o0))
      return(0.0);

   double currentHigh=MathMax(o0,c0);
   double currentLow=MathMin(o0,c0);
   double previousHigh=MathMax(o1,c1);
   double previousLow=MathMin(o1,c1);

   if(currentHigh>=previousHigh || currentLow<=previousLow)
      return(0.0);

   return(CPY_N(CPY_Ratio(CPY_Body(o0,c0),
                          CPY_Body(o1,c1)+CPY_EPSILON)));
}
//+------------------------------------------------------------------+
double CPY_PiercingScore(
   double o0,double c0,double o1,double c1)
{
   if(!(c1<o1 && c0>o0))
      return(0.0);

   double midpoint=(o1+c1)/2.0;

   if(!(o0<c1 && c0>midpoint && c0<o1))
      return(0.0);

   return(CPY_N(CPY_Ratio(c0-midpoint,
                          o1-midpoint+CPY_EPSILON)));
}
//+------------------------------------------------------------------+
double CPY_DarkCloudScore(
   double o0,double c0,double o1,double c1)
{
   if(!(c1>o1 && c0<o0))
      return(0.0);

   double midpoint=(o1+c1)/2.0;

   if(!(o0>c1 && c0<midpoint && c0>o1))
      return(0.0);

   return(CPY_N(CPY_Ratio(midpoint-c0,
                          midpoint-o1+CPY_EPSILON)));
}

//+------------------------------------------------------------------+
//| Main feature extraction function                                 |
//| Returns number of features. Returns -1 on failure.               |
//| shift=1: last fully closed candle.                                |
//+------------------------------------------------------------------+

int CPY_GetFeatures(
   string symbol,
   int timeframe,
   int shift,
   double &features[])
{
   ArrayResize(features,0);

   if(shift<1)
      return(-1);

   int bars=iBars(symbol,timeframe);

   if(bars<shift+CPY_HISTORY+CPY_ATR_PERIOD+5)
      return(-1);

   // ---------------------------------------------------------------
   // Load the latest candle
   // ---------------------------------------------------------------

   double o=iOpen(symbol,timeframe,shift);
   double h=iHigh(symbol,timeframe,shift);
   double l=iLow(symbol,timeframe,shift);
   double c=iClose(symbol,timeframe,shift);

   double atr=CPY_SafeATR(symbol,timeframe,shift);

   if(atr<=CPY_EPSILON || h<l || h<=0.0 || l<=0.0)
      return(-1);

   double range=CPY_Range(h,l);
   double body=CPY_Body(o,c);
   double upper=CPY_UpperWick(o,h,c);
   double lower=CPY_LowerWick(o,l,c);

   double bodyRatio=CPY_BodyRatio(o,h,l,c);
   double upperRatio=CPY_UpperRatio(o,h,l,c);
   double lowerRatio=CPY_LowerRatio(o,h,l,c);
   double clv=CPY_CLV(o,h,l,c);

   int direction=CPY_Direction(o,c);

   int count=0;

   // ---------------------------------------------------------------
   // Group 1: Candle anatomy (12 features)
   // ---------------------------------------------------------------

   CPY_Add(features,count,bodyRatio);
   CPY_Add(features,count,upperRatio);
   CPY_Add(features,count,lowerRatio);
   CPY_Add(features,count,clv);

   CPY_Add(features,count,
           CPY_S(CPY_Ratio(c-o,atr+CPY_EPSILON)));

   CPY_Add(features,count,
           CPY_N(CPY_Ratio(body,atr+CPY_EPSILON)/3.0));

   CPY_Add(features,count,
           CPY_N(CPY_Ratio(range,atr+CPY_EPSILON)/4.0));

   CPY_Add(features,count,
           CPY_N(CPY_Ratio(upper,atr+CPY_EPSILON)/3.0));

   CPY_Add(features,count,
           CPY_N(CPY_Ratio(lower,atr+CPY_EPSILON)/3.0));

   CPY_Add(features,count,
           CPY_S(CPY_Ratio(lower-upper,range+CPY_EPSILON)));

   CPY_Add(features,count,
           CPY_N(CPY_Ratio(body,upper+lower+CPY_EPSILON)/5.0));

   CPY_Add(features,count,(double)direction);

   // ---------------------------------------------------------------
   // Group 2: Buyer / Seller pressure (9 features)
   // ---------------------------------------------------------------

   double buyPressure=clv;
   double sellPressure=1.0-clv;
   double netPressure=2.0*clv-1.0;

   double bodyATR=CPY_Ratio(body,atr+CPY_EPSILON);

   CPY_Add(features,count,buyPressure);
   CPY_Add(features,count,sellPressure);
   CPY_Add(features,count,netPressure);

   CPY_Add(features,count,
           CPY_N(bodyATR/3.0)*buyPressure);

   CPY_Add(features,count,
           CPY_N(bodyATR/3.0)*sellPressure);

   CPY_Add(features,count,
           lowerRatio);

   CPY_Add(features,count,
           upperRatio);

   CPY_Add(features,count,
           CPY_N((clv-0.5)*2.0));

   CPY_Add(features,count,
           CPY_N((0.5-clv)*2.0));

   // ---------------------------------------------------------------
   // Group 3: Rejection and failed extensions (9 features)
   // ---------------------------------------------------------------

   double upperReject=upperRatio;
   double lowerReject=lowerRatio;

   double upperRejectStrength=upperReject*(1.0-clv);
   double lowerRejectStrength=lowerReject*clv;

   CPY_Add(features,count,upperReject);
   CPY_Add(features,count,lowerReject);

   CPY_Add(features,count,upperRejectStrength);
   CPY_Add(features,count,lowerRejectStrength);

   CPY_Add(features,count,
           CPY_N(2.0*MathMin(upperRatio,lowerRatio)));

   CPY_Add(features,count,
           CPY_S(CPY_Ratio(lower-upper,range+CPY_EPSILON)));

   double rangeATR=CPY_Ratio(range,atr+CPY_EPSILON);
   double expansion=CPY_N(rangeATR/3.0);

   CPY_Add(features,count,
           expansion*MathMax(upperRejectStrength,
                             lowerRejectStrength));

   double olderHigh=iHigh(symbol,timeframe,shift+1);
   double olderLow=iLow(symbol,timeframe,shift+1);

   double failedHigh=0.0;
   double failedLow=0.0;

   if(h>olderHigh && c<olderHigh)
      failedHigh=CPY_N(CPY_Ratio(h-olderHigh,
                                 range+CPY_EPSILON));

   if(l<olderLow && c>olderLow)
      failedLow=CPY_N(CPY_Ratio(olderLow-l,
                                range+CPY_EPSILON));

   CPY_Add(features,count,failedHigh);
   CPY_Add(features,count,failedLow);

   // ---------------------------------------------------------------
   // Group 4: Candlestick patterns (20 features)
   // ---------------------------------------------------------------

   double o1=iOpen(symbol,timeframe,shift+1);
   double h1=iHigh(symbol,timeframe,shift+1);
   double l1=iLow(symbol,timeframe,shift+1);
   double c1=iClose(symbol,timeframe,shift+1);

   double o2=iOpen(symbol,timeframe,shift+2);
   double h2=iHigh(symbol,timeframe,shift+2);
   double l2=iLow(symbol,timeframe,shift+2);
   double c2=iClose(symbol,timeframe,shift+2);

   double hammer=CPY_HammerGeometry(o,h,l,c);
   double shooting=CPY_ShootingStarGeometry(o,h,l,c);

   double doji=CPY_DojiScore(o,h,l,c);
   double spinning=CPY_SpinningTopScore(o,h,l,c);

   double dragonfly=
      doji*CPY_N(lowerRatio/0.60)*
      CPY_N((0.20-upperRatio)/0.20);

   double gravestone=
      doji*CPY_N(upperRatio/0.60)*
      CPY_N((0.20-lowerRatio)/0.20);

   double bullEngulf=
      CPY_BullEngulfScore(o,h,l,c,o1,h1,l1,c1);

   double bearEngulf=
      CPY_BearEngulfScore(o,h,l,c,o1,h1,l1,c1);

   double haramiBull=
      CPY_HaramiBullScore(o,c,o1,c1);

   double haramiBear=
      CPY_HaramiBearScore(o,c,o1,c1);

   double piercing=
      CPY_PiercingScore(o,c,o1,c1);

   double darkCloud=
      CPY_DarkCloudScore(o,c,o1,c1);

   double marubozuBull=
      CPY_MarubozuBullScore(o,h,l,c);

   double marubozuBear=
      CPY_MarubozuBearScore(o,h,l,c);

   double tweezTop=0.0;
   double tweezBottom=0.0;

   double tolerance=atr*0.10;

   if(MathAbs(h-h1)<=tolerance &&
      CPY_Direction(o,c)<0 &&
      CPY_Direction(o1,c1)>0)
      tweezTop=CPY_N(1.0-MathAbs(h-h1)/(tolerance+CPY_EPSILON));

   if(MathAbs(l-l1)<=tolerance &&
      CPY_Direction(o,c)>0 &&
      CPY_Direction(o1,c1)<0)
      tweezBottom=CPY_N(1.0-MathAbs(l-l1)/(tolerance+CPY_EPSILON));

   double morningStar=0.0;
   double eveningStar=0.0;

   double body0=CPY_Body(o,c);
   double body1=CPY_Body(o1,c1);
   double body2=CPY_Body(o2,c2);

   double middleSmall=CPY_N(1.0-
                     CPY_Ratio(body1,body2+CPY_EPSILON));

   if(c2<o2 && body2>atr*0.30 &&
      body1<body2*0.50 &&
      c>o &&
      c>(o2+c2)/2.0)
   {
      morningStar=CPY_N(
         CPY_Ratio(body0,body2+CPY_EPSILON))*middleSmall;
   }

   if(c2>o2 && body2>atr*0.30 &&
      body1<body2*0.50 &&
      c<o &&
      c<(o2+c2)/2.0)
   {
      eveningStar=CPY_N(
         CPY_Ratio(body0,body2+CPY_EPSILON))*middleSmall;
   }

   // Three consecutive bullish / bearish candles
   double threeBull=0.0;
   double threeBear=0.0;

   if(c>o && c1>o1 && c2>o2)
   {
      double strength=(body0+body1+body2)/
                      (3.0*atr+CPY_EPSILON);

      threeBull=CPY_N(strength/2.0);
   }

   if(c<o && c1<o1 && c2<o2)
   {
      double strength=(body0+body1+body2)/
                      (3.0*atr+CPY_EPSILON);

      threeBear=CPY_N(strength/2.0);
   }

   CPY_Add(features,count,doji);
   CPY_Add(features,count,spinning);
   CPY_Add(features,count,dragonfly);
   CPY_Add(features,count,gravestone);
   CPY_Add(features,count,hammer);
   CPY_Add(features,count,shooting);
   CPY_Add(features,count,marubozuBull);
   CPY_Add(features,count,marubozuBear);
   CPY_Add(features,count,bullEngulf);
   CPY_Add(features,count,bearEngulf);
   CPY_Add(features,count,haramiBull);
   CPY_Add(features,count,haramiBear);
   CPY_Add(features,count,piercing);
   CPY_Add(features,count,darkCloud);
   CPY_Add(features,count,tweezTop);
   CPY_Add(features,count,tweezBottom);
   CPY_Add(features,count,morningStar);
   CPY_Add(features,count,eveningStar);
   CPY_Add(features,count,threeBull);
   CPY_Add(features,count,threeBear);

   // ---------------------------------------------------------------
   // Group 5: Sequential psychology (20 candle window)
   // ---------------------------------------------------------------

   int bullCount=0;
   int bearCount=0;
   int neutralCount=0;

   int bullRun=0;
   int bearRun=0;

   double sumBody=0.0;
   double sumBuy=0.0;
   double sumSell=0.0;
   double sumRange=0.0;
   double sumWick=0.0;

   double sumOverlap=0.0;
   int overlapCount=0;

   double highest=-1.0e100;
   double lowest=1.0e100;

   double recentBody=0.0;
   double previousBody=0.0;

   double recentPressure=0.0;
   double previousPressure=0.0;

   double recentRange=0.0;
   double previousRange=0.0;

   double recentWick=0.0;
   double previousWick=0.0;

   int alternations=0;

   for(int i=0;i<CPY_HISTORY;i++)
   {
      int s=shift+i;

      double wiOpen=iOpen(symbol,timeframe,s);
      double wiHigh=iHigh(symbol,timeframe,s);
      double wiLow=iLow(symbol,timeframe,s);
      double wiClose=iClose(symbol,timeframe,s);

      double wiATR=CPY_SafeATR(symbol,timeframe,s);

      if(wiATR<=CPY_EPSILON || wiHigh<wiLow)
         return(-1);

      double wiBody=CPY_Body(wiOpen,wiClose);
      double wiRange=CPY_Range(wiHigh,wiLow);

      double wiBodyATR=CPY_Ratio(wiBody,wiATR);
      double wiRangeATR=CPY_Ratio(wiRange,wiATR);

      double wiCLV=CPY_CLV(wiOpen,wiHigh,wiLow,wiClose);

      double wiUpper=CPY_UpperRatio(
         wiOpen,wiHigh,wiLow,wiClose);

      double wiLower=CPY_LowerRatio(
         wiOpen,wiHigh,wiLow,wiClose);

      double wiWick=wiUpper+wiLower;

      int wiDir=CPY_Direction(wiOpen,wiClose);

      if(wiDir>0) bullCount++;
      else if(wiDir<0) bearCount++;
      else neutralCount++;

      sumBody+=wiBodyATR;
      sumBuy+=wiCLV;
      sumSell+=(1.0-wiCLV);
      sumRange+=wiRangeATR;
      sumWick+=wiWick;

      highest=MathMax(highest,wiHigh);
      lowest=MathMin(lowest,wiLow);

      if(i<5)
      {
         recentBody+=wiBodyATR;
         recentPressure+=(2.0*wiCLV-1.0);
         recentRange+=wiRangeATR;
         recentWick+=wiWick;
      }
      else if(i<10)
      {
         previousBody+=wiBodyATR;
         previousPressure+=(2.0*wiCLV-1.0);
         previousRange+=wiRangeATR;
         previousWick+=wiWick;
      }

      if(i<19)
      {
         int nextShift=s+1;

         double nextHigh=iHigh(symbol,timeframe,nextShift);
         double nextLow=iLow(symbol,timeframe,nextShift);

         double nextRange=CPY_Range(nextHigh,nextLow);

         double overlap=MathMax(
            0.0,
            MathMin(wiHigh,nextHigh)-MathMax(wiLow,nextLow)
         );

         double denominator=MathMin(wiRange,nextRange);

         sumOverlap+=CPY_N(
            CPY_Ratio(overlap,denominator+CPY_EPSILON));

         overlapCount++;

         double nextOpen=iOpen(symbol,timeframe,nextShift);
         double nextClose=iClose(symbol,timeframe,nextShift);

         if(wiDir!=0 &&
            CPY_Direction(nextOpen,nextClose)!=0 &&
            wiDir!=CPY_Direction(nextOpen,nextClose))
            alternations++;
      }
   }

   // Consecutive run beginning with the latest closed candle
   for(int r=0;r<CPY_HISTORY;r++)
   {
      int rs=shift+r;

      double ro=iOpen(symbol,timeframe,rs);
      double rc=iClose(symbol,timeframe,rs);

      if(CPY_Direction(ro,rc)!=1)
         break;

      bullRun++;
   }

   for(int q=0;q<CPY_HISTORY;q++)
   {
      int qs=shift+q;

      double qo=iOpen(symbol,timeframe,qs);
      double qc=iClose(symbol,timeframe,qs);

      if(CPY_Direction(qo,qc)!=-1)
         break;

      bearRun++;
   }

   double bullRatio=(double)bullCount/20.0;
   double bearRatio=(double)bearCount/20.0;
   double neutralRatio=(double)neutralCount/20.0;

   double avgBody=sumBody/20.0;
   double avgBuy=sumBuy/20.0;
   double avgSell=sumSell/20.0;
   double avgRange=sumRange/20.0;
   double avgWick=sumWick/20.0;

   double recentBodyAvg=recentBody/5.0;
   double previousBodyAvg=previousBody/5.0;

   double recentPressureAvg=recentPressure/5.0;
   double previousPressureAvg=previousPressure/5.0;

   double recentRangeAvg=recentRange/5.0;
   double previousRangeAvg=previousRange/5.0;

   double recentWickAvg=recentWick/5.0;
   double previousWickAvg=previousWick/5.0;

   double netMovement=CPY_Ratio(
      c-iClose(symbol,timeframe,shift+19),
      atr+CPY_EPSILON);

   double directionConsistency=
      CPY_N(MathAbs(bullCount-bearCount)/20.0);

   double directionAlternation=
      CPY_N((double)alternations/19.0);

   double bodyChange=CPY_S(
      CPY_Ratio(recentBodyAvg-previousBodyAvg,
                previousBodyAvg+CPY_EPSILON));

   double pressureChange=CPY_S(
      recentPressureAvg-previousPressureAvg);

   double rangeChange=CPY_S(
      CPY_Ratio(recentRangeAvg-previousRangeAvg,
                previousRangeAvg+CPY_EPSILON));

   double wickChange=CPY_S(
      recentWickAvg-previousWickAvg);

   double overlapAverage=
      CPY_Ratio(sumOverlap,MathMax(1,overlapCount));

   // Window price movement and normalized slope
   double windowReturn=0.0;

   double oldestClose=iClose(symbol,timeframe,shift+19);

   if(oldestClose>0.0)
      windowReturn=MathLog(c/oldestClose);

   // Regression slope of the 20 closing prices
   double sumX=0.0;
   double sumY=0.0;
   double sumXY=0.0;
   double sumX2=0.0;

   for(int j=0;j<CPY_HISTORY;j++)
   {
      double x=(double)j;
      double y=iClose(symbol,timeframe,shift+19-j);

      sumX+=x;
      sumY+=y;
      sumXY+=x*y;
      sumX2+=x*x;
   }

   double regressionDenominator=
      20.0*sumX2-sumX*sumX;

   double slope=0.0;

   if(MathAbs(regressionDenominator)>CPY_EPSILON)
      slope=(20.0*sumXY-sumX*sumY)/
            regressionDenominator;

   double normalizedSlope=
      CPY_Ratio(slope*20.0,atr+CPY_EPSILON);

   double candleDensity=
      CPY_Ratio(sumRange,
                CPY_Range(highest,lowest)+CPY_EPSILON);

   // 20 sequential features
   CPY_Add(features,count,bullRatio);
   CPY_Add(features,count,bearRatio);
   CPY_Add(features,count,neutralRatio);
   CPY_Add(features,count,CPY_S(2.0*bullRatio-1.0));
   CPY_Add(features,count,CPY_N(avgBody/3.0));
   CPY_Add(features,count,avgBuy);
   CPY_Add(features,count,avgSell);
   CPY_Add(features,count,CPY_S(netMovement/5.0));
   CPY_Add(features,count,CPY_S(windowReturn*100.0));
   CPY_Add(features,count,CPY_N((double)bullRun/20.0));
   CPY_Add(features,count,CPY_N((double)bearRun/20.0));
   CPY_Add(features,count,bodyChange);
   CPY_Add(features,count,pressureChange);
   CPY_Add(features,count,rangeChange);
   CPY_Add(features,count,wickChange);
   CPY_Add(features,count,overlapAverage);
   CPY_Add(features,count,CPY_N(candleDensity/5.0));
   CPY_Add(features,count,CPY_S(normalizedSlope/5.0));
   CPY_Add(features,count,directionConsistency);
   CPY_Add(features,count,directionAlternation);

   // ---------------------------------------------------------------
   // Group 6: Exhaustion and emotional behavior (10 features)
   // ---------------------------------------------------------------

   double largeCandle=CPY_N(rangeATR/3.0);

   double smallCandle=
      1.0-CPY_N(rangeATR/0.5);

   double rangeSpike=CPY_N(
      CPY_Ratio(rangeATR,avgRange+CPY_EPSILON)/3.0);

   double upTrendStrength=
      CPY_N(normalizedSlope/3.0)*bullRatio;

   double downTrendStrength=
      CPY_N(-normalizedSlope/3.0)*bearRatio;

   double recentUpperRejection=0.0;
   double recentLowerRejection=0.0;

   for(int k=0;k<5;k++)
   {
      int ks=shift+k;

      double ko=iOpen(symbol,timeframe,ks);
      double kh=iHigh(symbol,timeframe,ks);
      double kl=iLow(symbol,timeframe,ks);
      double kc=iClose(symbol,timeframe,ks);

      double ku=CPY_UpperRatio(ko,kh,kl,kc);
      double kd=CPY_LowerRatio(ko,kh,kl,kc);
      double kclv=CPY_CLV(ko,kh,kl,kc);

      recentUpperRejection+=ku*(1.0-kclv);
      recentLowerRejection+=kd*kclv;
   }

   recentUpperRejection/=5.0;
   recentLowerRejection/=5.0;

   double bodyWeakening=
      CPY_N(CPY_Ratio(previousBodyAvg-recentBodyAvg,
                      previousBodyAvg+CPY_EPSILON));

   double bullExhaustion=
      CPY_N(netMovement/5.0)*
      CPY_N(recentUpperRejection)*
      bodyWeakening;

   double bearExhaustion=
      CPY_N(-netMovement/5.0)*
      CPY_N(recentLowerRejection)*
      bodyWeakening;

   double acceleration=
      CPY_S(recentPressureAvg-previousPressureAvg);

   double momentumDecay=
      CPY_N(previousBodyAvg-recentBodyAvg);

   double effortResult=
      CPY_N(CPY_Ratio(body,range+CPY_EPSILON));

   double buyingClimax=
      largeCandle*
      CPY_N((double)bullRun/5.0)*
      CPY_N(upperRejectStrength);

   double sellingClimax=
      largeCandle*
      CPY_N((double)bearRun/5.0)*
      CPY_N(lowerRejectStrength);

   CPY_Add(features,count,largeCandle);
   CPY_Add(features,count,smallCandle);
   CPY_Add(features,count,rangeSpike);
   CPY_Add(features,count,upTrendStrength);
   CPY_Add(features,count,downTrendStrength);
   CPY_Add(features,count,bullExhaustion);
   CPY_Add(features,count,bearExhaustion);
   CPY_Add(features,count,acceleration);
   CPY_Add(features,count,momentumDecay);
   CPY_Add(features,count,
           MathMax(buyingClimax,sellingClimax));

   // ---------------------------------------------------------------
   // Group 7: Compression and indecision (8 features)
   // ---------------------------------------------------------------

   double insideBar=0.0;
   double outsideBar=0.0;

   if(h<h1 && l>l1)
      insideBar=1.0;

   if(h>h1 && l<l1)
      outsideBar=1.0;

   double compression=1.0-
      CPY_N(CPY_Ratio(recentRangeAvg,
                      previousRangeAvg+CPY_EPSILON));

   double bodyCompression=1.0-
      CPY_N(CPY_Ratio(recentBodyAvg,
                      previousBodyAvg+CPY_EPSILON));

   double dojiFrequency=0.0;

   for(int m=0;m<CPY_HISTORY;m++)
   {
      int ms=shift+m;

      double mo=iOpen(symbol,timeframe,ms);
      double mh=iHigh(symbol,timeframe,ms);
      double ml=iLow(symbol,timeframe,ms);
      double mc=iClose(symbol,timeframe,ms);

      if(CPY_DojiScore(mo,mh,ml,mc)>0.5)
         dojiFrequency++;
   }

   dojiFrequency/=20.0;

   double indecision=
      CPY_N(dojiFrequency)*CPY_N(avgWick);

   double windowRange=CPY_Range(highest,lowest);

   double highPressure=0.0;
   double lowPressure=0.0;

   if(windowRange>CPY_EPSILON)
   {
      for(int n=0;n<CPY_HISTORY;n++)
      {
         int ns=shift+n;

         double nc=iClose(symbol,timeframe,ns);

         if(nc>=highest-0.15*windowRange)
            highPressure++;

         if(nc<=lowest+0.15*windowRange)
            lowPressure++;
      }
   }

   highPressure/=20.0;
   lowPressure/=20.0;

   CPY_Add(features,count,insideBar);
   CPY_Add(features,count,outsideBar);
   CPY_Add(features,count,compression);
   CPY_Add(features,count,overlapAverage);
   CPY_Add(features,count,bodyCompression);
   CPY_Add(features,count,indecision);
   CPY_Add(features,count,highPressure);
   CPY_Add(features,count,lowPressure);

   // ---------------------------------------------------------------
   // Group 8: Contextual candle psychology (8 features)
   // ---------------------------------------------------------------

   double supportDistance=
      CPY_Ratio(c-lowest,atr+CPY_EPSILON);

   double resistanceDistance=
      CPY_Ratio(highest-c,atr+CPY_EPSILON);

   double supportProximity=
      1.0-CPY_N(supportDistance/5.0);

   double resistanceProximity=
      1.0-CPY_N(resistanceDistance/5.0);

   double currentHammerContext=
      hammer*supportProximity*downTrendStrength;

   double currentShootingContext=
      shooting*resistanceProximity*upTrendStrength;

   double bullishEngulfContext=
      bullEngulf*supportProximity;

   double bearishEngulfContext=
      bearEngulf*resistanceProximity;

   double bullishPressureAtSupport=
      lowerRejectStrength*supportProximity;

   double bearishPressureAtResistance=
      upperRejectStrength*resistanceProximity;

   CPY_Add(features,count,supportProximity);
   CPY_Add(features,count,resistanceProximity);
   CPY_Add(features,count,upTrendStrength);
   CPY_Add(features,count,downTrendStrength);
   CPY_Add(features,count,currentHammerContext);
   CPY_Add(features,count,currentShootingContext);
   CPY_Add(features,count,bullishEngulfContext);
   CPY_Add(features,count,bearishEngulfContext);

   // ---------------------------------------------------------------
   // Group 9: Additional M1 multi-candle patterns (8 features)
   // ---------------------------------------------------------------

   double o3=iOpen(symbol,timeframe,shift+3);
   double h3=iHigh(symbol,timeframe,shift+3);
   double l3=iLow(symbol,timeframe,shift+3);
   double c3=iClose(symbol,timeframe,shift+3);

   double o4=iOpen(symbol,timeframe,shift+4);
   double h4=iHigh(symbol,timeframe,shift+4);
   double l4=iLow(symbol,timeframe,shift+4);
   double c4=iClose(symbol,timeframe,shift+4);

   // 96: Inverted hammer geometry
   double invertedHammer=
      CPY_N(CPY_Ratio(upper,2.0*(body+CPY_EPSILON)))*
      CPY_N((0.20-lowerRatio)/0.20)*
      CPY_N((0.45-bodyRatio)/0.45);
   CPY_Add(features,count,invertedHammer);

   // 97: Hanging-man context: hammer geometry after an upswing
   CPY_Add(features,count,hammer*upTrendStrength);

   // 98: Three-inside-up: bearish candle, bullish harami, confirmation
   double middleBullHarami=0.0;
   if(c2<o2 && c1>o1 &&
      MathMax(o1,c1)<MathMax(o2,c2) &&
      MathMin(o1,c1)>MathMin(o2,c2))
      middleBullHarami=CPY_N(CPY_Ratio(body1,body2+CPY_EPSILON));
   double threeInsideUp=0.0;
   if(middleBullHarami>0.0 && c>o && c>=(o2+c2)/2.0)
      threeInsideUp=CPY_N(middleBullHarami*CPY_Ratio(body,atr+CPY_EPSILON));
   CPY_Add(features,count,threeInsideUp);

   // 99: Three-inside-down
   double middleBearHarami=0.0;
   if(c2>o2 && c1<o1 &&
      MathMax(o1,c1)<MathMax(o2,c2) &&
      MathMin(o1,c1)>MathMin(o2,c2))
      middleBearHarami=CPY_N(CPY_Ratio(body1,body2+CPY_EPSILON));
   double threeInsideDown=0.0;
   if(middleBearHarami>0.0 && c<o && c<=(o2+c2)/2.0)
      threeInsideDown=CPY_N(middleBearHarami*CPY_Ratio(body,atr+CPY_EPSILON));
   CPY_Add(features,count,threeInsideDown);

   // 100: Three-outside-up: engulfing reversal plus follow-through
   double threeOutsideUp=0.0;
   if(c1>o1 && c2<o2 &&
      o1<=c2 && c1>=o2 && c>o && c>h1)
      threeOutsideUp=CPY_N(CPY_Ratio(body,atr+CPY_EPSILON));
   CPY_Add(features,count,threeOutsideUp);

   // 101: Three-outside-down
   double threeOutsideDown=0.0;
   if(c1<o1 && c2>o2 &&
      o1>=c2 && c1<=o2 && c<o && c<l1)
      threeOutsideDown=CPY_N(CPY_Ratio(body,atr+CPY_EPSILON));
   CPY_Add(features,count,threeOutsideDown);

   // 102: Rising three methods (five-candle continuation pattern)
   double risingThree=0.0;
   bool risingPullback=(c3<o3 && c2<o2 && c1<o1 &&
      h3<=h4 && l3>=l4 && h2<=h4 && l2>=l4 &&
      h1<=h4 && l1>=l4);
   if(c4>o4 && (c4-o4)>atr*0.50 &&
      risingPullback && c>o && c>c4)
      risingThree=CPY_N(CPY_Ratio(c-c4,atr+CPY_EPSILON));
   CPY_Add(features,count,risingThree);

   // 103: Falling three methods
   double fallingThree=0.0;
   bool fallingPullback=(c3>o3 && c2>o2 && c1>o1 &&
      h3<=h4 && l3>=l4 && h2<=h4 && l2>=l4 &&
      h1<=h4 && l1>=l4);
   if(c4<o4 && (o4-c4)>atr*0.50 &&
      fallingPullback && c<o && c<c4)
      fallingThree=CPY_N(CPY_Ratio(c4-c,atr+CPY_EPSILON));
   CPY_Add(features,count,fallingThree);

   // ---------------------------------------------------------------
   // Final validation
   // ---------------------------------------------------------------

   if(count<=0)
      return(-1);

   for(int z=0;z<count;z++)
   {
      if(!MathIsValidNumber(features[z]))
         return(-1);
   }

   return(count);
}

//+------------------------------------------------------------------+
//| Returns the engine version                                       |
//+------------------------------------------------------------------+

string CPY_GetVersion()
{
   return(CPY_VERSION);
}

//+------------------------------------------------------------------+
//| Returns the required history window                              |
//+------------------------------------------------------------------+

int CPY_GetHistorySize()
{
   return(CPY_HISTORY);
}

//+------------------------------------------------------------------+
//| Returns the ATR period                                           |
//+------------------------------------------------------------------+

int CPY_GetATRPeriod()
{
   return(CPY_ATR_PERIOD);
}

//+------------------------------------------------------------------+
//| End of CandlePsychologyEngine                                    |
//+------------------------------------------------------------------+

#endif
