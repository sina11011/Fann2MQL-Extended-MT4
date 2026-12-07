/* Fann2MQL.cpp
 *
 * Copyright (C) 2008-2009 Mariusz Woloszyn
 *
 *  This file is part of Fann2MQL package
 *
 *  Fann2MQL is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  Fann2MQL is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Fann2MQL; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#include "stdafx.h"
#include "doublefann.h"
#include "fann_internal.h"
#include "windows.h"
#include <string>
#include "Fann2MQL.h"

#define F2M_MAX_THREADS 64

/* Convert the UTF-16 strings supplied by MQL4 to the ANSI paths expected by FANN. */
static bool F2M_WidePathToAnsi(const wchar_t *wide_path, std::string &ansi_path)
{
    int required;

    if (wide_path == NULL || wide_path[0] == L'\\0')
        return false;

    required = WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS,
                                   wide_path, -1, NULL, 0, NULL, NULL);
    if (required <= 1)
        return false;

    ansi_path.resize((size_t)required);
    if (WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS,
                            wide_path, -1, &ansi_path[0], required,
                            NULL, NULL) == 0)
    {
        ansi_path.clear();
        return false;
    }

    /* std::string size includes the terminating null written by the API. */
    ansi_path.resize((size_t)required - 1);
    return true;
}

/* array of FANN network structures */
struct fann *_fanns[ANNMAX];
/* array of output values of networks */
double* _outputs[ANNMAX];
/* index to last allocated network */
int _ann=-1;

/* Creates a standard fully connected backpropagation neural network.
 *  num_layers - The total number of layers including the input and the output layer.
 *  l1num - number of neurons in 1st layer (inputs)
 *  l2num, l3num, l4num - number of neurons in hidden and output layers (depending on num_layers).
 * Returns:
 *  handler to ann, -1 on error
 */
FANN2MQL_API int __stdcall f2M_create_standard(unsigned int num_layers, int l1num, int l2num, int l3num, int l4num)
{
    if (_ann >= ANNMAX - 1) return (-1);
    if (l1num < 1 || l2num < 1 || l3num < 1 || l4num < 1 ||
        num_layers < 2 || num_layers > 4) return (-1);

    _ann++;
    _fanns[_ann]=fann_create_standard(num_layers, l1num, l2num, l3num, l4num);
    if (_fanns[_ann]==NULL) {
        _ann--;
        return (-1);
    }
    _outputs[_ann]=NULL;
    return (_ann);
}

FANN2MQL_API int __stdcall f2M_create_standard_array(unsigned int num_layers, int *layer_sizes)
{
    unsigned int layers[64];
    struct fann *new_ann;
    unsigned int i;

    if (layer_sizes == NULL || num_layers < 2 || num_layers > 64) return (-1);
    if (_ann >= ANNMAX - 1) return (-1);

    for (i = 0; i < num_layers; i++) {
        if (layer_sizes[i] < 1) return (-1);
        layers[i] = (unsigned int)layer_sizes[i];
    }

    new_ann = fann_create_standard_array(num_layers, layers);
    if (new_ann == NULL) return (-1);

    _ann++;
    _fanns[_ann] = new_ann;
    _outputs[_ann] = NULL;
    return (_ann);
}

FANN2MQL_API int __stdcall f2M_destroy(int ann)
{
    int i;
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    fann_destroy(_fanns[ann]);
    _fanns[ann]=NULL;
    _outputs[ann]=NULL;
    if (ann==_ann) {
        _ann--;
        for (i=_ann; i>-1; i--) {
            if (_fanns[i]==NULL) _ann--;
            else break;
        }
    }
    return 0;
}

FANN2MQL_API int __stdcall f2M_destroy_all_anns()
{
    int i;
    for (i=0; i<=_ann; i++) {
        if (_fanns[i]!=NULL) fann_destroy(_fanns[i]);
        _fanns[i]=NULL;
        _outputs[i]=NULL;
    }
    _ann=-1;
    return 0;
}

FANN2MQL_API int __stdcall f2M_run(int ann, double *input_vector)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -2;
    if (input_vector==NULL) return -3;
    _outputs[ann]=fann_run(_fanns[ann], input_vector);
    if (_outputs[ann]==NULL) return -4;
    return 0;
}

FANN2MQL_API double __stdcall f2M_get_output(int ann, int output)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return DOUBLE_ERROR;
    if (_outputs[ann]==NULL) return DOUBLE_ERROR;
    if (output<0 || output>=f2M_get_num_output(ann)) return DOUBLE_ERROR;
    return _outputs[ann][output];
}

FANN2MQL_API int __stdcall f2M_randomize_weights(int ann, double min_weight, double max_weight)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    fann_randomize_weights(_fanns[ann], min_weight, max_weight);
    return 0;
}

FANN2MQL_API int __stdcall f2M_get_num_input(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    return fann_get_num_input(_fanns[ann]);
}

FANN2MQL_API int __stdcall f2M_get_num_output(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    return fann_get_num_output(_fanns[ann]);
}

FANN2MQL_API int __stdcall f2M_train(int ann, double *input_vector, double *output_vector)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    if (input_vector==NULL || output_vector==NULL) return -1;
    fann_train(_fanns[ann], input_vector, output_vector);
    return 0;
}

FANN2MQL_API int __stdcall f2M_train_weighted(int ann, double *input_vector, double *output_vector, double sample_weight)
{
    if (ann < 0 || ann > _ann || _fanns[ann] == NULL) return -1;
    if (input_vector == NULL || output_vector == NULL) return -1;
    if (sample_weight != sample_weight || sample_weight < 0.0 || sample_weight > 1.0) return -2;
    fann_train_weighted(_fanns[ann], input_vector, output_vector, sample_weight);
    return 0;
}

FANN2MQL_API int __stdcall f2M_train_fast(int ann, double *input_vector, double *output_vector)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -1;
    if (input_vector==NULL || output_vector==NULL) return -1;
    fann_train(_fanns[ann], input_vector, output_vector);
    return 0;
}

FANN2MQL_API int __stdcall f2M_test(int ann, double *input_vector, double *output_vector)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -1;
    if (input_vector==NULL || output_vector==NULL) return -1;
    _outputs[ann]=fann_test(_fanns[ann], input_vector, output_vector);
    if (_outputs[ann]==NULL) return -1;
    return 0;
}

FANN2MQL_API double __stdcall f2M_get_MSE(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    return (double)fann_get_MSE(_fanns[ann]);
}

FANN2MQL_API int __stdcall f2M_get_bit_fail(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    return fann_get_bit_fail(_fanns[ann]);
}

FANN2MQL_API int __stdcall f2M_reset_MSE(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    fann_reset_MSE(_fanns[ann]);
    return 0;
}

FANN2MQL_API int __stdcall f2M_get_training_algorithm(int ann)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    return (fann_get_training_algorithm(_fanns[ann]));
}

FANN2MQL_API int __stdcall f2M_set_training_algorithm(int ann, int training_algorithm)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    fann_set_training_algorithm(_fanns[ann], (fann_train_enum)training_algorithm);
    return 0;
}

FANN2MQL_API int __stdcall f2M_set_act_function_layer(int ann, int activation_function, int layer)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -1;
    fann_set_activation_function_layer(_fanns[ann], (fann_activationfunc_enum)activation_function, layer);
    return 0;
}

FANN2MQL_API int __stdcall f2M_set_act_function_hidden(int ann, int activation_function)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -1;
    fann_set_activation_function_hidden(_fanns[ann], (fann_activationfunc_enum)activation_function);
    return 0;
}

FANN2MQL_API int __stdcall f2M_set_act_function_output(int ann, int activation_function)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return -1;
    fann_set_activation_function_output(_fanns[ann], (fann_activationfunc_enum)activation_function);
    return 0;
}

FANN2MQL_API int __stdcall f2M_train_on_file(int ann, char *filename, unsigned int max_epoch, float desired_error)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    if (filename == NULL) return (-1);
    fann_train_on_file(_fanns[ann], filename, max_epoch, 0, desired_error);
    return 0;
}

/* Legacy ANSI entry point retained for binary compatibility. */
FANN2MQL_API int __stdcall f2M_create_from_file(char *path)
{
    if (path == NULL || _ann >= ANNMAX - 1) return (-1);
    _ann++;
    _fanns[_ann]=fann_create_from_file(path);
    if (_fanns[_ann]==NULL) {
        _ann--;
        return (-1);
    }
    _outputs[_ann]=NULL;
    return (_ann);
}

/* Legacy ANSI entry point retained for binary compatibility. */
FANN2MQL_API int __stdcall f2M_save(int ann, char *path)
{
    if (ann<0 || ann>_ann || _fanns[ann]==NULL || path==NULL) return (-1);
    return fann_save(_fanns[ann], path);
}

/* Unicode entry points for MQL4 string arguments. */
FANN2MQL_API int __stdcall f2M_create_from_file_w(const wchar_t *wide_path)
{
    std::string ansi_path;
    if (!F2M_WidePathToAnsi(wide_path, ansi_path)) return (-1);
    return f2M_create_from_file(&ansi_path[0]);
}

FANN2MQL_API int __stdcall f2M_save_w(int ann, const wchar_t *wide_path)
{
    std::string ansi_path;
    if (ann<0 || ann>_ann || _fanns[ann]==NULL) return (-1);
    if (!F2M_WidePathToAnsi(wide_path, ansi_path)) return (-1);
    return fann_save(_fanns[ann], ansi_path.c_str());
}
