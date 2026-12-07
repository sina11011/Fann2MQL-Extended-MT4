/* Fann2MQL.h
 *
 * Copyright (C) 2008-2009 Mariusz Woloszyn
 * This file is part of Fann2MQL package.
 * Fann2MQL is free software under the GNU General Public License, version 2 or later.
 */
#ifdef FANN2MQL_EXPORTS
#define FANN2MQL_API __declspec(dllexport)
#else
#define FANN2MQL_API __declspec(dllimport)
#endif

#define ANNMAX 1024
#define DOUBLE_ERROR -100000000
#define F2M_MAX_THREADS 64

typedef struct rTD {
    int ann_start;
    int ann_count;
    int* anns;
    double * input_vector;
    int ret;
    HANDLE mutexH;
    DWORD threadId;
} runThreadedData;

extern struct fann *_fanns[ANNMAX];
extern double* _outputs[ANNMAX];
extern int _ann;

FANN2MQL_API int __stdcall f2M_create_standard(unsigned int num_layers, int l1num, int l2num, int l3num, int l4num);
FANN2MQL_API int __stdcall f2M_create_standard_array(unsigned int num_layers, int *layer_sizes);
FANN2MQL_API int __stdcall f2M_destroy(int ann);
FANN2MQL_API int __stdcall f2M_destroy_all_anns();
FANN2MQL_API int __stdcall f2M_run(int ann, double *input_vector);
FANN2MQL_API double __stdcall f2M_get_output(int ann, int output);
FANN2MQL_API int __stdcall f2M_randomize_weights(int ann, double min_weight, double max_weight);
FANN2MQL_API int __stdcall f2M_get_num_input(int ann);
FANN2MQL_API int __stdcall f2M_get_num_output(int ann);

FANN2MQL_API int __stdcall f2M_train(int ann, double *input_vector, double *output_vector);
FANN2MQL_API int __stdcall f2M_train_weighted(int ann, double *input_vector, double *output_vector, double sample_weight);
FANN2MQL_API int __stdcall f2M_train_fast(int ann, double *input_vector, double *output_vector);
FANN2MQL_API int __stdcall f2M_test(int ann, double *input_vector, double *output_vector);
FANN2MQL_API double __stdcall f2M_get_MSE(int ann);
FANN2MQL_API int __stdcall f2M_get_bit_fail(int ann);
FANN2MQL_API int __stdcall f2M_reset_MSE(int ann);
FANN2MQL_API int __stdcall f2M_get_training_algorithm(int ann);
FANN2MQL_API int __stdcall f2M_set_training_algorithm(int ann, int training_algorithm);
FANN2MQL_API int __stdcall f2M_set_act_function_layer(int ann, int activation_function, int layer);
FANN2MQL_API int __stdcall f2M_set_act_function_hidden(int ann, int activation_function);
FANN2MQL_API int __stdcall f2M_set_act_function_output(int ann, int activation_function);

FANN2MQL_API int __stdcall f2M_train_on_file(int ann, char *filename, unsigned int max_epoch, float desired_error);

/* Legacy ANSI file functions. */
FANN2MQL_API int __stdcall f2M_create_from_file(char *path);
FANN2MQL_API int __stdcall f2M_save(int ann, char *path);

/* Unicode file functions for MQL4 strings. */
FANN2MQL_API int __stdcall f2M_create_from_file_w(const wchar_t *path);
FANN2MQL_API int __stdcall f2M_save_w(int ann, const wchar_t *path);

#if 0
FANN2MQL_API int __stdcall f2M_threads_init(int num_threads);
FANN2MQL_API int __stdcall f2M_threads_deinit();
FANN2MQL_API int __stdcall f2m_run_threaded(int anns_count, int anns[], double *input_vector);
#endif
