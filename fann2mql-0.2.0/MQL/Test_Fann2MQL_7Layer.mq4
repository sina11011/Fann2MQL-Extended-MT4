#property strict
#property version   "1.00"

#include <Fann2MQL.mqh>

int OnInit()
{
   int layers[7];
   double input_vector[256];
   int network;
   int run_result;
   int i;

   layers[0]=256;
   layers[1]=128;
   layers[2]=64;
   layers[3]=32;
   layers[4]=16;
   layers[5]=8;
   layers[6]=4;

   for(i=0; i<256; i++)
      input_vector[i]=0.0;

   Print("Fann2MQL 7-layer smoke test started");

   network=f2M_create_standard_array(7,layers);
   if(network < 0)
   {
      Print("ERROR: network creation failed");
      return(INIT_FAILED);
   }

   Print("Network handle = ",network);
   Print("Inputs = ",f2M_get_num_input(network));
   Print("Outputs = ",f2M_get_num_output(network));

   if(f2M_get_num_input(network)!=256 || f2M_get_num_output(network)!=4)
   {
      Print("ERROR: network dimensions mismatch");
      f2M_destroy(network);
      return(INIT_FAILED);
   }

   run_result=f2M_run(network,input_vector);
   if(run_result!=0)
   {
      Print("ERROR: f2M_run returned ",run_result);
      f2M_destroy(network);
      return(INIT_FAILED);
   }

   for(i=0; i<4; i++)
      Print("Output ",i," = ",DoubleToString(f2M_get_output(network,i),10));

   if(f2M_destroy(network)!=0)
   {
      Print("ERROR: network destroy failed");
      return(INIT_FAILED);
   }

   Print("TEST PASSED: 256-128-64-32-16-8-4 network created, executed and destroyed");
   return(INIT_SUCCEEDED);
}
