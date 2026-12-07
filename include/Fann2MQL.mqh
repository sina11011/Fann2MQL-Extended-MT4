#ifndef __FANN2MQL_PROJECT_MQH__
#define __FANN2MQL_PROJECT_MQH__
#property strict

#import "Fann2MQL.dll"
int    f2M_create_standard_array(int num_layers,int &layer_sizes[]);
int    f2M_destroy(int ann);
int    f2M_run(int ann,double &input_vector[]);
double f2M_get_output(int ann,int output);
int    f2M_randomize_weights(int ann,double min_weight,double max_weight);
int    f2M_get_num_input(int ann);
int    f2M_get_num_output(int ann);
int    f2M_train(int ann,double &input_vector[],double &output_vector[]);
int    f2M_train_weighted(int ann,double &input_vector[],double &output_vector[],double sample_weight);
int    f2M_train_on_file(int ann,uchar &filename[],int max_epoch,float desired_error);
int    f2M_test(int ann,double &input_vector[],double &output_vector[]);
double f2M_get_MSE(int ann);
int    f2M_reset_MSE(int ann);
int    f2M_set_training_algorithm(int ann,int training_algorithm);
int    f2M_set_act_function_hidden(int ann,int activation_function);
int    f2M_set_act_function_output(int ann,int activation_function);
int    f2M_create_from_file_w(string path);
int    f2M_save_w(int ann,string path);
#import

#define FANN_LINEAR                     0
#define FANN_THRESHOLD                  1
#define FANN_THRESHOLD_SYMMETRIC        2
#define FANN_SIGMOID                    3
#define FANN_SIGMOID_STEPWISE            4
#define FANN_SIGMOID_SYMMETRIC          5
#define FANN_SIGMOID_SYMMETRIC_STEPWISE  6
#define FANN_GAUSSIAN                    7
#define FANN_GAUSSIAN_SYMMETRIC          8
#define FANN_GAUSSIAN_STEPWISE           9
#define FANN_ELLIOT                     10
#define FANN_ELLIOT_SYMMETRIC            11
#define FANN_LINEAR_PIECE                12
#define FANN_LINEAR_PIECE_SYMMETRIC      13
#define FANN_SIN_SYMMETRIC               14
#define FANN_COS_SYMMETRIC               15
#define FANN_SIN                        16
#define FANN_COS                        17

#define FANN_TRAIN_INCREMENTAL           0
#define FANN_TRAIN_BATCH                 1
#define FANN_TRAIN_RPROP                 2
#define FANN_TRAIN_QUICKPROP             3

int f2M_train_on_file_string(int ann,string filename,int max_epoch,float desired_error)
{
   uchar path[];
   StringToCharArray(filename,path,0,-1,CP_ACP);
   return f2M_train_on_file(ann,path,max_epoch,desired_error);
}

#define F2M_INPUT_COUNT                  256
#define F2M_OUTPUT_COUNT                 4

int F2M_CreateProjectNetwork()
{
   int sizes[7];
   sizes[0]=256;
   sizes[1]=128;
   sizes[2]=64;
   sizes[3]=32;
   sizes[4]=16;
   sizes[5]=8;
   sizes[6]=4;
   return f2M_create_standard_array(7,sizes);
}

bool F2M_ValidateNetwork(int ann)
{
   if(ann<0) return false;
   if(f2M_get_num_input(ann)!=F2M_INPUT_COUNT) return false;
   if(f2M_get_num_output(ann)!=F2M_OUTPUT_COUNT) return false;
   return true;
}

bool F2M_ConfigureNetwork(int ann)
{
   if(ann<0) return false;
   // Weighted training requires proportional gradient updates.
   if(f2M_set_training_algorithm(ann,FANN_TRAIN_INCREMENTAL)!=0) return false;
   if(f2M_set_act_function_hidden(ann,FANN_SIGMOID_SYMMETRIC)!=0) return false;
   if(f2M_set_act_function_output(ann,FANN_SIGMOID)!=0) return false;
   return true;
}
#endif
