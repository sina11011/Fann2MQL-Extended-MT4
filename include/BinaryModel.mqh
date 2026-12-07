#ifndef __BINARY_MODEL_MQH__
#define __BINARY_MODEL_MQH__
#property strict
#include <Fann2MQL.mqh>
#include <BinaryFeatureEngine.mqh>

#define BM_MODEL_FILE "BinaryOpportunityModel.net"

string BM_ModelPath()
{
   return TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL4\\Files\\"+BM_MODEL_FILE;
}

int BM_Load(string path)
{
   int ann=f2M_create_from_file_w(path);
   if(ann<0) return -1;
   if(!F2M_ValidateNetwork(ann))
   {
      f2M_destroy(ann);
      return -1;
   }
   return ann;
}

int BM_Create()
{
   int ann=F2M_CreateProjectNetwork();
   if(ann<0) return -1;
   if(!F2M_ValidateNetwork(ann) || !F2M_ConfigureNetwork(ann))
   {
      f2M_destroy(ann);
      return -1;
   }
   f2M_randomize_weights(ann,-0.10,0.10);
   return ann;
}

bool BM_Save(int ann,string path)
{
   if(!F2M_ValidateNetwork(ann)) return false;
   return (f2M_save_w(ann,path)==0);
}

bool BM_Predict(int ann,double &features[],double &outputs[])
{
   if(ArraySize(features)!=256 || !F2M_ValidateNetwork(ann)) return false;
   if(f2M_run(ann,features)!=0) return false;
   ArrayResize(outputs,4);
   for(int i=0;i<4;i++)
   {
      outputs[i]=f2M_get_output(ann,i);
      if(!MathIsValidNumber(outputs[i]) || outputs[i]<0.0 || outputs[i]>1.0)
      {
         ArrayResize(outputs,0);
         return false;
      }
   }
   return true;
}

int BM_ExpiryFromOutput(double normalized)
{
   double v=MathMax(0.0,MathMin(1.0,normalized));
   return (int)MathRound(3.0+v*27.0);
}

double BM_ExpiryTarget(int minutes)
{
   return MathMax(0.0,MathMin(1.0,(minutes-3.0)/27.0));
}
#endif
