
#ifndef __TECHNICAL_ANALYSIS_ENGINE_MQH__
#define __TECHNICAL_ANALYSIS_ENGINE_MQH__

#property strict

#define TA_VERSION "1.1"
#define TA_FEATURE_COUNT 72
#define TA_EPSILON 0.00000001

//==============================================================
// BASIC UTILITIES
//==============================================================

double TA_Clip(double value,double minimum,double maximum)
{
   if(value<minimum) return minimum;
   if(value>maximum) return maximum;
   return value;
}

double TA_N(double value)
{
   if(!MathIsValidNumber(value)) return 0.0;
   return TA_Clip(value,-1.0,1.0);
}

double TA_Ratio(double numerator,double denominator)
{
   if(MathAbs(denominator)<TA_EPSILON) return 0.0;
   return numerator/denominator;
}

double TA_Sign(double value)
{
   if(value>0.0) return 1.0;
   if(value<0.0) return -1.0;
   return 0.0;
}

double TA_ATR(string symbol,int timeframe,int period,int shift)
{
   double value=iATR(symbol,timeframe,period,shift);

   if(!MathIsValidNumber(value) || value<=0.0)
      return 0.0;

   return value;
}

void TA_Add(double &features[],double value)
{
   int size=ArraySize(features);
   ArrayResize(features,size+1);

   if(!MathIsValidNumber(value))
      value=0.0;

   features[size]=value;
}

//==============================================================
// PRICE DATA UTILITIES
//==============================================================

double TA_Highest(string symbol,int timeframe,
                  int start,int count)
{
   double result=-1.0e100;

   for(int i=start;i<start+count;i++)
   {
      double value=iHigh(symbol,timeframe,i);
      if(value>result) result=value;
   }

   return result;
}

double TA_Lowest(string symbol,int timeframe,
                 int start,int count)
{
   double result=1.0e100;

   for(int i=start;i<start+count;i++)
   {
      double value=iLow(symbol,timeframe,i);
      if(value<result) result=value;
   }

   return result;
}

double TA_AverageRange(string symbol,int timeframe,
                       int start,int count)
{
   double total=0.0;

   for(int i=start;i<start+count;i++)
      total+=iHigh(symbol,timeframe,i)-
             iLow(symbol,timeframe,i);

   return total/count;
}

int TA_CountHigherHighs(string symbol,int timeframe,
                        int start,int count)
{
   int result=0;

   for(int i=start;i<start+count-1;i++)
   {
      if(iHigh(symbol,timeframe,i)>
         iHigh(symbol,timeframe,i+1))
         result++;
   }

   return result;
}

int TA_CountLowerLows(string symbol,int timeframe,
                      int start,int count)
{
   int result=0;

   for(int i=start;i<start+count-1;i++)
   {
      if(iLow(symbol,timeframe,i)<
         iLow(symbol,timeframe,i+1))
         result++;
   }

   return result;
}

//==============================================================
// SWING DETECTION
//==============================================================

bool TA_IsSwingHigh(string symbol,int timeframe,
                    int shift,int depth)
{
   double value=iHigh(symbol,timeframe,shift);

   for(int i=1;i<=depth;i++)
   {
      if(iHigh(symbol,timeframe,shift-i)>=value)
         return false;

      if(iHigh(symbol,timeframe,shift+i)>value)
         return false;
   }

   return true;
}

bool TA_IsSwingLow(string symbol,int timeframe,
                   int shift,int depth)
{
   double value=iLow(symbol,timeframe,shift);

   for(int i=1;i<=depth;i++)
   {
      if(iLow(symbol,timeframe,shift-i)<=value)
         return false;

      if(iLow(symbol,timeframe,shift+i)<value)
         return false;
   }

   return true;
}

//==============================================================
// ENGINE VERSION
//==============================================================

string TA_GetVersion()
{
   return TA_VERSION;
}

//==============================================================
// MAIN FEATURE EXTRACTION ENGINE
//
// Output: 64 features
// Input: symbol, timeframe, shift
//
// shift=1 means latest closed candle.
//==============================================================

int TA_GetFeatures(string symbol,
                   int timeframe,
                   int shift,
                   double &features[])
{
   ArrayResize(features,0);

   if(shift<1)
      return -1;

   int bars=iBars(symbol,timeframe);

   if(bars<shift+100)
      return -1;

   double o=iOpen(symbol,timeframe,shift);
   double h=iHigh(symbol,timeframe,shift);
   double l=iLow(symbol,timeframe,shift);
   double c=iClose(symbol,timeframe,shift);

   double c1=iClose(symbol,timeframe,shift+1);
   double h1=iHigh(symbol,timeframe,shift+1);
   double l1=iLow(symbol,timeframe,shift+1);

   double atr=TA_ATR(symbol,timeframe,14,shift);

   if(atr<=TA_EPSILON || h<=l)
      return -1;

   double ema20=iMA(symbol,timeframe,20,0,
                    MODE_EMA,PRICE_CLOSE,shift);

   double ema50=iMA(symbol,timeframe,50,0,
                    MODE_EMA,PRICE_CLOSE,shift);

   double ema20prev=iMA(symbol,timeframe,20,0,
                        MODE_EMA,PRICE_CLOSE,shift+5);

   double range=h-l;
   double body=MathAbs(c-o);

   double highest20=TA_Highest(symbol,timeframe,shift,20);
   double lowest20=TA_Lowest(symbol,timeframe,shift,20);

   double highest50=TA_Highest(symbol,timeframe,shift,50);
   double lowest50=TA_Lowest(symbol,timeframe,shift,50);

   double range20=highest20-lowest20;
   double range50=highest50-lowest50;

   double position20=TA_Ratio(c-lowest20,range20);
   double position50=TA_Ratio(c-lowest50,range50);

   //===========================================================
   // GROUP 1: TREND AND PRICE ACTION (8 FEATURES)
   //===========================================================

   // 0: Price distance from EMA20
   TA_Add(features,TA_N((c-ema20)/atr));

   // 1: EMA20 vs EMA50
   TA_Add(features,TA_N((ema20-ema50)/atr));

   // 2: EMA20 slope
   TA_Add(features,TA_N((ema20-ema20prev)/(atr*5.0)));

   // 3: Price position relative to EMA50
   TA_Add(features,TA_N((c-ema50)/atr));

   // 4: Recent directional movement
   TA_Add(features,TA_N((c-c1)/atr));

   // 5: Market efficiency ratio
   double netMove=MathAbs(c-iClose(symbol,timeframe,shift+19));
   double totalMove=0.0;

   for(int i=shift;i<shift+19;i++)
   {
      totalMove+=MathAbs(
         iClose(symbol,timeframe,i)-
         iClose(symbol,timeframe,i+1)
      );
   }

   TA_Add(features,TA_Clip(
      TA_Ratio(netMove,totalMove),0.0,1.0));

   // 6: Higher high frequency
   TA_Add(features,
      TA_CountHigherHighs(symbol,timeframe,shift,20)/19.0);

   // 7: Lower low frequency
   TA_Add(features,
      TA_CountLowerLows(symbol,timeframe,shift,20)/19.0);

   //===========================================================
   // GROUP 2: MARKET STRUCTURE (8 FEATURES)
   //===========================================================

   double swingHigh=TA_Highest(symbol,timeframe,shift+2,20);
   double swingLow=TA_Lowest(symbol,timeframe,shift+2,20);

   double oldHigh=TA_Highest(symbol,timeframe,shift+22,20);
   double oldLow=TA_Lowest(symbol,timeframe,shift+22,20);

   // 8: Break of structure upward
   TA_Add(features,c>swingHigh ? 1.0:0.0);

   // 9: Break of structure downward
   TA_Add(features,c<swingLow ? 1.0:0.0);

   // 10: Higher structural high
   TA_Add(features,TA_N((swingHigh-oldHigh)/atr));

   // 11: Higher structural low
   TA_Add(features,TA_N((swingLow-oldLow)/atr));

   // 12: Price distance from recent swing high
   TA_Add(features,TA_N((c-swingHigh)/atr));

   // 13: Price distance from recent swing low
   TA_Add(features,TA_N((c-swingLow)/atr));

   // 14: Structural directional bias
   TA_Add(features,TA_N(
      ((swingHigh-oldHigh)+(swingLow-oldLow))/(2.0*atr)));

   // 15: Approximate change of structure
   double previousMid=(oldHigh+oldLow)/2.0;
   double currentMid=(swingHigh+swingLow)/2.0;

   TA_Add(features,TA_N((currentMid-previousMid)/atr));

   //===========================================================
   // GROUP 3: SUPPORT AND RESISTANCE (8 FEATURES)
   //===========================================================

   // 16: Distance to 20-bar resistance
   TA_Add(features,TA_N((highest20-c)/atr));

   // 17: Distance to 20-bar support
   TA_Add(features,TA_N((c-lowest20)/atr));

   // 18: Distance to 50-bar resistance
   TA_Add(features,TA_N((highest50-c)/atr));

   // 19: Distance to 50-bar support
   TA_Add(features,TA_N((c-lowest50)/atr));

   // 20: Position in 20-bar range
   TA_Add(features,TA_Clip(position20,0.0,1.0));

   // 21: Position in 50-bar range
   TA_Add(features,TA_Clip(position50,0.0,1.0));

   // 22: Resistance proximity
   TA_Add(features,TA_Clip(
      1.0-TA_Ratio(highest20-c,atr*2.0),0.0,1.0));

   // 23: Support proximity
   TA_Add(features,TA_Clip(
      1.0-TA_Ratio(c-lowest20,atr*2.0),0.0,1.0));

   //===========================================================
   // GROUP 4: TECHNICAL INDICATORS (16 FEATURES)
   //===========================================================

   double rsi=iRSI(symbol,timeframe,14,
                   PRICE_CLOSE,shift);

   double rsiPrev=iRSI(symbol,timeframe,14,
                       PRICE_CLOSE,shift+1);

   // 24: RSI normalized
   TA_Add(features,TA_N((rsi-50.0)/50.0));

   // 25: RSI change
   TA_Add(features,TA_N((rsi-rsiPrev)/20.0));

   double macd=iMACD(symbol,timeframe,12,26,9,
                     PRICE_CLOSE,MODE_MAIN,shift);

   double macdSignal=iMACD(symbol,timeframe,12,26,9,
                           PRICE_CLOSE,MODE_SIGNAL,shift);

   // 26: MACD main
   TA_Add(features,TA_N(macd/atr));

   // 27: MACD histogram
   TA_Add(features,TA_N((macd-macdSignal)/atr));

   double adx=iADX(symbol,timeframe,14,
                   PRICE_CLOSE,MODE_MAIN,shift);

   double plusDI=iADX(symbol,timeframe,14,
                      PRICE_CLOSE,MODE_PLUSDI,shift);

   double minusDI=iADX(symbol,timeframe,14,
                       PRICE_CLOSE,MODE_MINUSDI,shift);

   // 28: ADX strength
   TA_Add(features,TA_Clip(adx/100.0,0.0,1.0));

   // 29: Directional index difference
   TA_Add(features,TA_N((plusDI-minusDI)/100.0));

   double stochK=iStochastic(symbol,timeframe,5,3,3,
                             MODE_SMA,0,MODE_MAIN,shift);

   double stochD=iStochastic(symbol,timeframe,5,3,3,
                             MODE_SMA,0,MODE_SIGNAL,shift);

   // 30: Stochastic K
   TA_Add(features,TA_N((stochK-50.0)/50.0));

   // 31: Stochastic K-D
   TA_Add(features,TA_N((stochK-stochD)/50.0));

   double cci=iCCI(symbol,timeframe,20,
                   PRICE_TYPICAL,shift);

   // 32: CCI
   TA_Add(features,TA_N(cci/200.0));

   double wpr=iWPR(symbol,timeframe,14,shift);

   // 33: Williams %R
   TA_Add(features,TA_N((wpr+50.0)/50.0));

   double upper=iBands(symbol,timeframe,20,2.0,0,
                       PRICE_CLOSE,MODE_UPPER,shift);

   double lower=iBands(symbol,timeframe,20,2.0,0,
                       PRICE_CLOSE,MODE_LOWER,shift);

   double middle=iBands(symbol,timeframe,20,2.0,0,
                        PRICE_CLOSE,MODE_MAIN,shift);

   // 34: Bollinger %B
   TA_Add(features,TA_N(
      2.0*TA_Ratio(c-lower,upper-lower)-1.0));

   // 35: Bollinger bandwidth
   TA_Add(features,TA_Clip(
      TA_Ratio(upper-lower,atr*4.0),0.0,2.0)/2.0);

   // 36: Price distance from Bollinger middle
   TA_Add(features,TA_N((c-middle)/atr));

   double momentum=iMomentum(symbol,timeframe,14,
                             PRICE_CLOSE,shift);

   // 37: Momentum
   TA_Add(features,TA_N((momentum-100.0)/10.0));

   // 38: EMA20/EMA50 crossover direction
   TA_Add(features,TA_Sign(ema20-ema50));

   // 39: EMA20 price relationship
   TA_Add(features,TA_N((c-ema20)/atr));

   //===========================================================
   // GROUP 5: VOLATILITY AND MOMENTUM (8 FEATURES)
   //===========================================================

   double atrPrev=TA_ATR(symbol,timeframe,14,shift+10);

   double avgRange=TA_AverageRange(symbol,timeframe,
                                   shift,20);

   double avgOldRange=TA_AverageRange(symbol,timeframe,
                                      shift+20,20);

   // 40: ATR relative to price
   TA_Add(features,TA_Clip(
      TA_Ratio(atr,c)*100.0,0.0,5.0)/5.0);

   // 41: ATR regime
   TA_Add(features,TA_N(
      TA_Ratio(atr-atrPrev,atrPrev)));

   // 42: Current candle range / ATR
   TA_Add(features,TA_Clip(range/atr,0.0,3.0)/3.0);

   // 43: Average range / ATR
   TA_Add(features,TA_Clip(avgRange/atr,0.0,3.0)/3.0);

   // 44: Volatility expansion
   TA_Add(features,TA_N(
      TA_Ratio(avgRange-avgOldRange,atr)));

   // 45: Candle body / range
   TA_Add(features,TA_Clip(
      TA_Ratio(body,range),0.0,1.0));

   // 46: Directional candle pressure
   TA_Add(features,TA_N(TA_Ratio(c-o,range)));

   // 47: Momentum acceleration
   double change1=c-c1;
   double change2=c1-iClose(symbol,timeframe,shift+2);

   TA_Add(features,TA_N((change1-change2)/atr));

   //===========================================================
   // GROUP 6: CHART PATTERN APPROXIMATIONS (8 FEATURES)
   //===========================================================

   double high10=TA_Highest(symbol,timeframe,shift,10);
   double low10=TA_Lowest(symbol,timeframe,shift,10);

   double highOld=TA_Highest(symbol,timeframe,shift+10,10);
   double lowOld=TA_Lowest(symbol,timeframe,shift+10,10);

   // 48: Double top approximation
   double doubleTopDiff=MathAbs(high10-highOld);

   TA_Add(features,TA_Clip(
      1.0-TA_Ratio(doubleTopDiff,atr),0.0,1.0));

   // 49: Double bottom approximation
   double doubleBottomDiff=MathAbs(low10-lowOld);

   TA_Add(features,TA_Clip(
      1.0-TA_Ratio(doubleBottomDiff,atr),0.0,1.0));

   // 50: Ascending triangle approximation
   TA_Add(features,TA_Clip(
      TA_Ratio(high10-highOld,atr),0.0,1.0));

   // 51: Descending triangle approximation
   TA_Add(features,TA_Clip(
      TA_Ratio(lowOld-low10,atr),0.0,1.0));

   // 52: Contracting range
   TA_Add(features,TA_Clip(
      1.0-TA_Ratio(high10-low10,
                   highOld-lowOld),0.0,1.0));

   // 53: Channel direction
   TA_Add(features,TA_N(
      ((high10-highOld)+(low10-lowOld))/(2.0*atr)));

   // 54: Potential bullish breakout
   TA_Add(features,c>highOld ? 1.0:0.0);

   // 55: Potential bearish breakout
   TA_Add(features,c<lowOld ? 1.0:0.0);

   //===========================================================
   // GROUP 7: LIQUIDITY AND VOLUME (8 FEATURES)
   //===========================================================

   double volumeCurrent=(double)iVolume(symbol,timeframe,shift);
   double volumeAverage=0.0;

   for(int i=shift+1;i<shift+21;i++)
      volumeAverage+=(double)iVolume(symbol,timeframe,i);

   volumeAverage/=20.0;

   double equalHigh=TA_Highest(symbol,timeframe,shift+1,20);
   double equalLow=TA_Lowest(symbol,timeframe,shift+1,20);

   // 56: Relative tick volume
   TA_Add(features,TA_Clip(
      TA_Ratio(volumeCurrent,volumeAverage),0.0,3.0)/3.0);

// 57: Equal highs proximity
TA_Add(features,TA_Clip(
   1.0-TA_Ratio(MathAbs(equalHigh-h),atr),
   0.0,1.0));

// 58: Equal lows proximity
TA_Add(features,TA_Clip(
   1.0-TA_Ratio(equalLow-l,atr),
   0.0,1.0));

   // 59: Upper liquidity sweep
   TA_Add(features,
      (h>equalHigh && c<equalHigh) ? 1.0:0.0);

   // 60: Lower liquidity sweep
   TA_Add(features,
      (l<equalLow && c>equalLow) ? 1.0:0.0);

   // 61: Bullish rejection after lower sweep
   TA_Add(features,
      (l<equalLow && c>equalLow && c>o) ? 1.0:0.0);

   // 62: Bearish rejection after upper sweep
   TA_Add(features,
      (h>equalHigh && c<equalHigh && c<o) ? 1.0:0.0);

   // 63: Volume confirmation of candle direction
   double volumeRatio=TA_Ratio(volumeCurrent,volumeAverage);

   TA_Add(features,TA_N(
      TA_Sign(c-o)*TA_Clip(volumeRatio,0.0,2.0)/2.0));

   //===========================================================
   // GROUP 8: M1 CANDLE / PRICE-ACTION PATTERNS (8 FEATURES)
   //===========================================================

   double previousOpen=iOpen(symbol,timeframe,shift+1);
   double candleUpper=TA_Ratio(h-MathMax(o,c),range);
   double candleLower=TA_Ratio(MathMin(o,c)-l,range);
   double candleBody=TA_Ratio(body,range);

   // 64: Inside bar
   TA_Add(features,(h<h1 && l>l1) ? 1.0:0.0);

   // 65: Outside bar
   TA_Add(features,(h>h1 && l<l1) ? 1.0:0.0);

   // 66: Bullish lower-wick rejection / pin bar
   TA_Add(features,TA_Clip(candleLower/0.70,0.0,1.0)*
      TA_Clip((0.20-candleUpper)/0.20,0.0,1.0)*
      TA_Clip((0.45-candleBody)/0.45,0.0,1.0));

   // 67: Bearish upper-wick rejection / pin bar
   TA_Add(features,TA_Clip(candleUpper/0.70,0.0,1.0)*
      TA_Clip((0.20-candleLower)/0.20,0.0,1.0)*
      TA_Clip((0.45-candleBody)/0.45,0.0,1.0));

   // 68: Bullish two-candle outside reversal
   TA_Add(features,(c>o && c1<previousOpen &&
      o<=c1 && c>=previousOpen) ? 1.0:0.0);

   // 69: Bearish two-candle outside reversal
   TA_Add(features,(c<o && c1>previousOpen &&
      o>=c1 && c<=previousOpen) ? 1.0:0.0);

   // 70: Close location value, normalized to [-1,1]
   TA_Add(features,TA_N(2.0*TA_Ratio(c-l,range)-1.0));

   // 71: Five-bar directional displacement relative to ATR
   TA_Add(features,TA_N((c-iClose(symbol,timeframe,shift+5))/(atr*3.0)));

   //===========================================================
   // FINAL VALIDATION
   //===========================================================

   if(ArraySize(features)!=TA_FEATURE_COUNT)
   {
      ArrayResize(features,0);
      return -1;
   }

   for(int j=0;j<TA_FEATURE_COUNT;j++)
   {
      if(!MathIsValidNumber(features[j]))
      {
         ArrayResize(features,0);
         return -1;
      }
   }

   return TA_FEATURE_COUNT;
}

//==============================================================
// END OF ENGINE
//==============================================================

#endif
