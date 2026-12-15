// Single-producer, single-consumer ring of float samples.
// The audio thread writes, the Dart thread reads; neither ever blocks.
#ifndef SAC_RING_BUFFER_H
#define SAC_RING_BUFFER_H

#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  float* data;
  size_t capacity;  // in samples
  atomic_size_t write_pos;
  atomic_size_t read_pos;
} sac_ring;

static int sac_ring_init(sac_ring* r, size_t capacity) {
  r->data = (float*)calloc(capacity, sizeof(float));
  r->capacity = capacity;
  atomic_store(&r->write_pos, 0);
  atomic_store(&r->read_pos, 0);
  return r->data ? 0 : -1;
}

static void sac_ring_free(sac_ring* r) {
  free(r->data);
  r->data = NULL;
}

// Writes samples (zeros when src is NULL); drops what does not fit.
static void sac_ring_write(sac_ring* r, const float* src, size_t count) {
  size_t w = atomic_load_explicit(&r->write_pos, memory_order_relaxed);
  size_t rd = atomic_load_explicit(&r->read_pos, memory_order_acquire);
  size_t space = r->capacity - (w - rd);
  if (count > space) count = space;
  size_t start = w % r->capacity;
  size_t first = r->capacity - start;
  if (first > count) first = count;
  if (src) {
    memcpy(r->data + start, src, first * sizeof(float));
    memcpy(r->data, src + first, (count - first) * sizeof(float));
  } else {
    memset(r->data + start, 0, first * sizeof(float));
    memset(r->data, 0, (count - first) * sizeof(float));
  }
  atomic_store_explicit(&r->write_pos, w + count, memory_order_release);
}

static size_t sac_ring_read(sac_ring* r, float* dst, size_t count) {
  size_t rd = atomic_load_explicit(&r->read_pos, memory_order_relaxed);
  size_t w = atomic_load_explicit(&r->write_pos, memory_order_acquire);
  size_t avail = w - rd;
  if (count > avail) count = avail;
  size_t start = rd % r->capacity;
  size_t first = r->capacity - start;
  if (first > count) first = count;
  memcpy(dst, r->data + start, first * sizeof(float));
  memcpy(dst + first, r->data, (count - first) * sizeof(float));
  atomic_store_explicit(&r->read_pos, rd + count, memory_order_release);
  return count;
}

#endif
