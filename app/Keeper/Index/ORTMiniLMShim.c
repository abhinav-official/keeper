#include "ORTMiniLMShim.h"
#include "onnxruntime_c_api.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

struct ORTMiniLMHandle {
    const OrtApi *api;
    OrtEnv *env;
    OrtSessionOptions *session_options;
    OrtSession *session;
    OrtMemoryInfo *memory_info;
};

static char *dupstr(const char *s) {
    if (!s) return NULL;
    size_t n = strlen(s);
    char *p = (char *)malloc(n + 1);
    if (!p) return NULL;
    memcpy(p, s, n + 1);
    return p;
}

static void set_error(char **out_error, const char *msg) {
    if (out_error) *out_error = dupstr(msg);
}

static void set_ort_error(const OrtApi *api, OrtStatus *status, char **out_error) {
    if (!status) return;
    const char *msg = api->GetErrorMessage(status);
    set_error(out_error, msg ? msg : "ORT error");
    api->ReleaseStatus(status);
}

ORTMiniLMHandle *ortshim_create(const char *model_path, char **out_error) {
    if (out_error) *out_error = NULL;
    const OrtApiBase *base = OrtGetApiBase();
    if (!base) { set_error(out_error, "OrtGetApiBase returned NULL"); return NULL; }
    const OrtApi *api = base->GetApi(ORT_API_VERSION);
    if (!api) { set_error(out_error, "OrtGetApi returned NULL (API version mismatch)"); return NULL; }

    ORTMiniLMHandle *h = (ORTMiniLMHandle *)calloc(1, sizeof(ORTMiniLMHandle));
    if (!h) { set_error(out_error, "Out of memory"); return NULL; }
    h->api = api;

    OrtStatus *st = NULL;
    st = api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "keeper", &h->env);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    st = api->CreateSessionOptions(&h->session_options);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    st = api->SetSessionGraphOptimizationLevel(h->session_options, ORT_ENABLE_BASIC);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    st = api->SetIntraOpNumThreads(h->session_options, 1);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }
    st = api->SetInterOpNumThreads(h->session_options, 1);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    st = api->CreateSession(h->env, model_path, h->session_options, &h->session);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    st = api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &h->memory_info);
    if (st) { set_ort_error(api, st, out_error); ortshim_destroy(h); return NULL; }

    return h;
}

int ortshim_run(ORTMiniLMHandle *handle,
                const int64_t *input_ids,
                const int64_t *attention_mask,
                const int64_t *token_type_ids,
                size_t seq_len,
                float **output_data,
                size_t *out_seq_len,
                size_t *out_hidden_size,
                char **out_error) {
    if (out_error) *out_error = NULL;
    if (output_data) *output_data = NULL;
    if (out_seq_len) *out_seq_len = 0;
    if (out_hidden_size) *out_hidden_size = 0;
    if (!handle || !handle->api || !handle->session) { set_error(out_error, "ORT handle is null"); return 1; }
    if (seq_len == 0) { set_error(out_error, "seq_len is 0"); return 2; }

    const OrtApi *api = handle->api;
    OrtStatus *st = NULL;
    OrtValue *input_ids_tensor = NULL;
    OrtValue *attention_mask_tensor = NULL;
    OrtValue *token_type_ids_tensor = NULL;
    OrtValue *output_tensor = NULL;

    int64_t shape[2] = {1, (int64_t)seq_len};
    size_t tensor_len = seq_len * sizeof(int64_t);

    st = api->CreateTensorWithDataAsOrtValue(handle->memory_info, (void *)input_ids, tensor_len, shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &input_ids_tensor);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }
    st = api->CreateTensorWithDataAsOrtValue(handle->memory_info, (void *)attention_mask, tensor_len, shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &attention_mask_tensor);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }
    st = api->CreateTensorWithDataAsOrtValue(handle->memory_info, (void *)token_type_ids, tensor_len, shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &token_type_ids_tensor);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }

    const char *input_names[3] = {"input_ids", "attention_mask", "token_type_ids"};
    const OrtValue *inputs[3] = {input_ids_tensor, attention_mask_tensor, token_type_ids_tensor};
    const char *output_names[1] = {"last_hidden_state"};

    st = api->Run(handle->session, NULL, input_names, inputs, 3, output_names, 1, &output_tensor);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }

    OrtTensorTypeAndShapeInfo *shape_info = NULL;
    st = api->GetTensorTypeAndShape(output_tensor, &shape_info);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }

    size_t dim_count = 0;
    st = api->GetDimensionsCount(shape_info, &dim_count);
    if (st) { set_ort_error(api, st, out_error); api->ReleaseTensorTypeAndShapeInfo(shape_info); goto cleanup; }
    if (dim_count != 3) {
        char buf[128];
        snprintf(buf, sizeof(buf), "Unexpected output rank %zu (expected 3)", dim_count);
        set_error(out_error, buf);
        api->ReleaseTensorTypeAndShapeInfo(shape_info);
        goto cleanup;
    }
    int64_t dims[3] = {0,0,0};
    st = api->GetDimensions(shape_info, dims, dim_count);
    if (st) { set_ort_error(api, st, out_error); api->ReleaseTensorTypeAndShapeInfo(shape_info); goto cleanup; }
    api->ReleaseTensorTypeAndShapeInfo(shape_info);

    size_t out_count = 0;
    // dims: [batch, seq, hidden]
    if (dims[0] != 1 || dims[1] <= 0 || dims[2] <= 0) {
        set_error(out_error, "Unexpected output shape");
        goto cleanup;
    }
    out_count = (size_t)dims[0] * (size_t)dims[1] * (size_t)dims[2];

    float *data = NULL;
    st = api->GetTensorMutableData(output_tensor, (void **)&data);
    if (st) { set_ort_error(api, st, out_error); goto cleanup; }
    if (!data) { set_error(out_error, "Output tensor data is null"); goto cleanup; }

    float *copy = (float *)malloc(out_count * sizeof(float));
    if (!copy) { set_error(out_error, "Out of memory copying output"); goto cleanup; }
    memcpy(copy, data, out_count * sizeof(float));
    *output_data = copy;
    *out_seq_len = (size_t)dims[1];
    *out_hidden_size = (size_t)dims[2];

    api->ReleaseValue(output_tensor);
    api->ReleaseValue(token_type_ids_tensor);
    api->ReleaseValue(attention_mask_tensor);
    api->ReleaseValue(input_ids_tensor);
    return 0;

cleanup:
    if (output_tensor) api->ReleaseValue(output_tensor);
    if (token_type_ids_tensor) api->ReleaseValue(token_type_ids_tensor);
    if (attention_mask_tensor) api->ReleaseValue(attention_mask_tensor);
    if (input_ids_tensor) api->ReleaseValue(input_ids_tensor);
    return 3;
}

void ortshim_destroy(ORTMiniLMHandle *handle) {
    if (!handle) return;
    const OrtApi *api = handle->api;
    if (api) {
        if (handle->memory_info) api->ReleaseMemoryInfo(handle->memory_info);
        if (handle->session) api->ReleaseSession(handle->session);
        if (handle->session_options) api->ReleaseSessionOptions(handle->session_options);
        if (handle->env) api->ReleaseEnv(handle->env);
    }
    free(handle);
}

void ortshim_free_string(char *s) { free(s); }
void ortshim_free_floats(float *p) { free(p); }
