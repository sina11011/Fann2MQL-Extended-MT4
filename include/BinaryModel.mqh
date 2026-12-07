
#ifndef __BINARY_MODEL_MQH__
#define __BINARY_MODEL_MQH__

#property strict

#include <Fann2MQL.mqh>
#include <BinaryFeatureEngine.mqh>

//==================================================
// MODEL CONFIGURATION
//==================================================

#define BM_MODEL_FILE "BinaryOpportunityModel.net"

#define BM_INPUT_COUNT  256
#define BM_OUTPUT_COUNT 4

// Output indexes
#define BM_CALL_EXPIRY_INDEX     0
#define BM_CALL_CONFIDENCE_INDEX 1
#define BM_PUT_EXPIRY_INDEX      2
#define BM_PUT_CONFIDENCE_INDEX  3

// Expiry limits
#define BM_MIN_EXPIRY_MINUTES 3
#define BM_MAX_EXPIRY_MINUTES 30

// Positive expiry outputs start above zero.
// Zero is reserved for NO OPPORTUNITY.
#define BM_EXPIRY_SCALE 28.0

//==================================================
// MODEL PATH
//==================================================

string BM_ModelPath()
{
   return TerminalInfoString(TERMINAL_DATA_PATH)
          + "\\MQL4\\Files\\"
          + BM_MODEL_FILE;
}

//==================================================
// LOAD MODEL
//==================================================

int BM_Load(string path)
{
   int ann = f2M_create_from_file_w(path);

   if(ann < 0)
      return -1;

   if(!F2M_ValidateNetwork(ann))
   {
      f2M_destroy(ann);
      return -1;
   }

   return ann;
}

//==================================================
// CREATE MODEL
//==================================================

int BM_Create()
{
   int ann = F2M_CreateProjectNetwork();

   if(ann < 0)
      return -1;

   if(!F2M_ValidateNetwork(ann) ||
      !F2M_ConfigureNetwork(ann))
   {
      f2M_destroy(ann);
      return -1;
   }

   f2M_randomize_weights(ann, -0.10, 0.10);

   return ann;
}

//==================================================
// SAVE MODEL
//==================================================

bool BM_Save(int ann, string path)
{
   if(!F2M_ValidateNetwork(ann))
      return false;

   return (f2M_save_w(ann, path) == 0);
}

//==================================================
// PREDICT
//==================================================

bool BM_Predict(int ann,
                double &features[],
                double &outputs[])
{
   if(ArraySize(features) != BM_INPUT_COUNT)
      return false;

   if(!F2M_ValidateNetwork(ann))
      return false;

   if(f2M_run(ann, features) != 0)
      return false;

   ArrayResize(outputs, BM_OUTPUT_COUNT);

   for(int i = 0; i < BM_OUTPUT_COUNT; i++)
   {
      outputs[i] = f2M_get_output(ann, i);

      if(!MathIsValidNumber(outputs[i]) ||
         outputs[i] < 0.0 ||
         outputs[i] > 1.0)
      {
         ArrayResize(outputs, 0);
         return false;
      }
   }

   return true;
}

//==================================================
// EXPIRY OUTPUT DECODER
//
// Output = 0       : NO OPPORTUNITY
// Output > 0       : Valid expiry encoding
//
// 3 minutes  -> 1/28
// 30 minutes -> 1
//==================================================

int BM_ExpiryFromOutput(double normalized)
{
   if(!MathIsValidNumber(normalized))
      return 0;

   if(normalized <= 0.0)
      return 0;

   normalized = MathMin(1.0, normalized);

   double minimumPositiveOutput =
      1.0 / (2.0 * BM_EXPIRY_SCALE);

   if(normalized < minimumPositiveOutput)
      return 0;

   int minutes = (int)MathRound(
      2.0 + normalized * BM_EXPIRY_SCALE
   );

   if(minutes < BM_MIN_EXPIRY_MINUTES ||
      minutes > BM_MAX_EXPIRY_MINUTES)
      return 0;

   return minutes;
}

//==================================================
// EXPIRY TARGET ENCODER
//
// No opportunity:
//     minutes = 0
//     target  = 0
//
// Valid opportunity:
//     minutes = 3..30
//     target  = (minutes - 2) / 28
//==================================================

double BM_ExpiryTarget(int minutes)
{
   if(minutes == 0)
      return 0.0;

   if(minutes < BM_MIN_EXPIRY_MINUTES ||
      minutes > BM_MAX_EXPIRY_MINUTES)
      return 0.0;

   return (minutes - 2.0) / BM_EXPIRY_SCALE;
}

//==================================================
// OPPORTUNITY VALIDATION
//==================================================

bool BM_HasCallOpportunity(double &outputs[])
{
   if(ArraySize(outputs) < BM_OUTPUT_COUNT)
      return false;

   int expiry = BM_ExpiryFromOutput(
      outputs[BM_CALL_EXPIRY_INDEX]
   );

   double confidence =
      outputs[BM_CALL_CONFIDENCE_INDEX];

   if(expiry == 0 || confidence <= 0.0)
      return false;

   return true;
}

//--------------------------------------------------

bool BM_HasPutOpportunity(double &outputs[])
{
   if(ArraySize(outputs) < BM_OUTPUT_COUNT)
      return false;

   int expiry = BM_ExpiryFromOutput(
      outputs[BM_PUT_EXPIRY_INDEX]
   );

   double confidence =
      outputs[BM_PUT_CONFIDENCE_INDEX];

   if(expiry == 0 || confidence <= 0.0)
      return false;

   return true;
}

//==================================================
// NO OPPORTUNITY TARGET
//==================================================

void BM_SetNoCallOpportunity(double &targets[])
{
   if(ArraySize(targets) < BM_OUTPUT_COUNT)
      return;

   targets[BM_CALL_EXPIRY_INDEX]     = 0.0;
   targets[BM_CALL_CONFIDENCE_INDEX] = 0.0;
}

//--------------------------------------------------

void BM_SetNoPutOpportunity(double &targets[])
{
   if(ArraySize(targets) < BM_OUTPUT_COUNT)
      return;

   targets[BM_PUT_EXPIRY_INDEX]     = 0.0;
   targets[BM_PUT_CONFIDENCE_INDEX] = 0.0;
}

//--------------------------------------------------

void BM_SetNoOpportunities(double &targets[])
{
   if(ArraySize(targets) < BM_OUTPUT_COUNT)
      return;

   for(int i = 0; i < BM_OUTPUT_COUNT; i++)
      targets[i] = 0.0;
}

#endif
