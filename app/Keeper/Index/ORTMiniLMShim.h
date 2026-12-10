#ifndef ORTMiniLMShim_h
#define ORTMiniLMShim_h

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ORTMiniLMHandle ORTMiniLMHandle;

// Creates an ORT session for the given model path. Returns NULL on failure.
// out_error (if non-NULL) receives a malloc'd error string; caller frees with ortshim_free_string.
ORTMiniLMHandle *ortshim_create(const char *model_path, char **out_error);

// Runs inference. Inputs are int64 arrays of shape [1, seq_len].
// output_data receives a malloc'd float array of shape [1, seq_len, hidden_size].
// out_seq_len and out_hidden_size are set. Caller frees output_data with ortshim_free_floats.
// Returns 0 on success, non-zero on failure.
int ortshim_run(ORTMiniLMHandle *handle,
                const int64_t *input_ids,
                const int64_t *attention_mask,
                const int64_t *token_type_ids,
                size_t seq_len,
                float **output_data,
                size_t *out_seq_len,
                size_t *out_hidden_size,
                char **out_error);

void ortshim_destroy(ORTMiniLMHandle *handle);
void ortshim_free_string(char *s);
void ortshim_free_floats(float *p);

#ifdef __cplusplus
}
#endif

#endif
