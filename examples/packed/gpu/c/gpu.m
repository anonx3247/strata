// A small C face over Metal and MPS: a device, buffers of 32-bit floats,
// and a matrix product that waits for the GPU.
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <stdint.h>

typedef struct {
  void *device;
  void *queue;
} Gpu;

static int64_t live_buffers;

void *lab_gpu_open(void) {
  id<MTLDevice> device = MTLCreateSystemDefaultDevice();
  if (!device) return NULL;
  Gpu *g = malloc(sizeof(Gpu));
  g->device = (__bridge_retained void *)device;
  g->queue = (__bridge_retained void *)[device newCommandQueue];
  return g;
}

void lab_gpu_close(void *p) {
  Gpu *g = p;
  CFRelease(g->queue);
  CFRelease(g->device);
  free(g);
}

void *lab_gpu_buffer(void *p, int64_t floats) {
  Gpu *g = p;
  id<MTLDevice> device = (__bridge id<MTLDevice>)g->device;
  id<MTLBuffer> b = [device newBufferWithLength:(NSUInteger)(floats * 4) options:MTLResourceStorageModeShared];
  live_buffers++;
  return (__bridge_retained void *)b;
}

void lab_gpu_buffer_free(void *b) {
  live_buffers--;
  CFRelease(b);
}

int64_t lab_gpu_live_buffers(void) { return live_buffers; }

void lab_gpu_write(void *b, const double *xs, int64_t n) {
  float *d = [(__bridge id<MTLBuffer>)b contents];
  for (int64_t i = 0; i < n; i++) d[i] = (float)xs[i];
}

void lab_gpu_read(void *b, double *xs, int64_t n) {
  const float *d = [(__bridge id<MTLBuffer>)b contents];
  for (int64_t i = 0; i < n; i++) xs[i] = d[i];
}

void lab_gpu_matmul(void *p, void *a, void *b, void *c, int64_t m, int64_t k, int64_t n) {
  @autoreleasepool {
    Gpu *g = p;
    id<MTLDevice> device = (__bridge id<MTLDevice>)g->device;
    id<MTLCommandQueue> queue = (__bridge id<MTLCommandQueue>)g->queue;
    MPSMatrixDescriptor *da = [MPSMatrixDescriptor matrixDescriptorWithRows:m columns:k rowBytes:k * 4 dataType:MPSDataTypeFloat32];
    MPSMatrixDescriptor *db = [MPSMatrixDescriptor matrixDescriptorWithRows:k columns:n rowBytes:n * 4 dataType:MPSDataTypeFloat32];
    MPSMatrixDescriptor *dc = [MPSMatrixDescriptor matrixDescriptorWithRows:m columns:n rowBytes:n * 4 dataType:MPSDataTypeFloat32];
    MPSMatrix *ma = [[MPSMatrix alloc] initWithBuffer:(__bridge id<MTLBuffer>)a descriptor:da];
    MPSMatrix *mb = [[MPSMatrix alloc] initWithBuffer:(__bridge id<MTLBuffer>)b descriptor:db];
    MPSMatrix *mc = [[MPSMatrix alloc] initWithBuffer:(__bridge id<MTLBuffer>)c descriptor:dc];
    MPSMatrixMultiplication *mul = [[MPSMatrixMultiplication alloc] initWithDevice:device transposeLeft:NO transposeRight:NO resultRows:m resultColumns:n interiorColumns:k alpha:1.0 beta:0.0];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [mul encodeToCommandBuffer:cb leftMatrix:ma rightMatrix:mb resultMatrix:mc];
    [cb commit];
    [cb waitUntilCompleted];
  }
}
