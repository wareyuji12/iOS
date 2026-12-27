// ============================================================================
// KovaMachHandler — eats faults from OUR OWN dylib silently.
//
// Technique: subscribe to EXC_MASK_BAD_ACCESS/BAD_INSTRUCTION/ARITHMETIC on
// our task, run a hand-rolled mach_msg loop (no MIG), on each exception:
//   1. parse the raw mach exception message
//   2. thread_get_state(ARM_THREAD_STATE64)
//   3. if PC is inside our dylib → PC += 4, thread_set_state, reply SUCCESS
//   4. else reply FAILURE (default crash path runs, KovaCrashLog logs it)
// ============================================================================
#import <Foundation/Foundation.h>
#import "KovaMachHandler.h"
#include <mach/mach.h>
#include <mach/thread_status.h>
#include <mach/arm/thread_state.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

static mach_port_t s_excPort = MACH_PORT_NULL;
static _Atomic(uintptr_t) s_selfBase = 0;
static _Atomic(uintptr_t) s_selfEnd  = 0;

extern "C" void KovaMach_SetSelfRange(const void* base, unsigned long size) {
    uintptr_t b = (uintptr_t)base;
    atomic_store_explicit(&s_selfBase, b,       memory_order_release);
    atomic_store_explicit(&s_selfEnd,  b + size, memory_order_release);
}

static inline bool KovaMach_InOurRange(uintptr_t pc) {
    uintptr_t b = atomic_load_explicit(&s_selfBase, memory_order_acquire);
    uintptr_t e = atomic_load_explicit(&s_selfEnd,  memory_order_acquire);
    return b != 0 && pc >= b && pc < e;
}

// Raw exception message format (matches Darwin's mach_exc_raise request).
// See: xnu osfmk/mach/exc.defs — exception_raise (msgh_id = 2401).
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t    header;
    mach_msg_body_t      body;
    mach_msg_port_descriptor_t thread;
    mach_msg_port_descriptor_t task;
    NDR_record_t         NDR;
    exception_type_t     exception;
    mach_msg_type_number_t code_count;
    integer_t            code[2];        // 32-bit code
} exc_raise_request_t;

typedef struct {
    mach_msg_header_t    header;
    NDR_record_t         NDR;
    kern_return_t        RetCode;
} exc_raise_reply_t;
#pragma pack(pop)

static void* KovaMach_ServerThread(void* /*arg*/) {
    pthread_setname_np("KovaMachSrv");
    exc_raise_request_t req;
    exc_raise_reply_t   rep;

    for (;;) {
        memset(&req, 0, sizeof(req));
        kern_return_t kr = mach_msg(&req.header,
                                     MACH_RCV_MSG | MACH_RCV_LARGE,
                                     0, sizeof(req),
                                     s_excPort,
                                     MACH_MSG_TIMEOUT_NONE,
                                     MACH_PORT_NULL);
        if (kr != KERN_SUCCESS) {
            NSLog(@"[sys][mach] mach_msg recv kr=%d — server exit", kr);
            return nullptr;
        }

        kern_return_t retCode = KERN_FAILURE;
        mach_port_t thread = req.thread.name;

        arm_thread_state64_t state;
        mach_msg_type_number_t cnt = ARM_THREAD_STATE64_COUNT;
        kr = thread_get_state(thread, ARM_THREAD_STATE64,
                              (thread_state_t)&state, &cnt);
        if (kr == KERN_SUCCESS) {
            uintptr_t pc = (uintptr_t)__darwin_arm_thread_state64_get_pc(state);
            if (KovaMach_InOurRange(pc)) {
                // Advance past the faulting instruction (ARM64 = 4 bytes).
                __darwin_arm_thread_state64_set_pc_fptr(state, (void*)(pc + 4));
                thread_set_state(thread, ARM_THREAD_STATE64,
                                 (thread_state_t)&state, ARM_THREAD_STATE64_COUNT);
                retCode = KERN_SUCCESS;
            }
        }

        // Drop the moved port refs so we don't leak them.
        mach_port_deallocate(mach_task_self(), req.thread.name);
        mach_port_deallocate(mach_task_self(), req.task.name);

        // Build reply.
        memset(&rep, 0, sizeof(rep));
        rep.header.msgh_bits        = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(req.header.msgh_bits), 0);
        rep.header.msgh_size        = sizeof(rep);
        rep.header.msgh_remote_port = req.header.msgh_remote_port;
        rep.header.msgh_local_port  = MACH_PORT_NULL;
        rep.header.msgh_id          = req.header.msgh_id + 100;  // reply id
        rep.NDR                     = req.NDR;
        rep.RetCode                 = retCode;

        mach_msg(&rep.header, MACH_SEND_MSG,
                 sizeof(rep), 0, MACH_PORT_NULL,
                 MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
    }
}

extern "C" void KovaMach_Install(void) {
    static bool installed = false;
    if (installed) return;

    kern_return_t kr = mach_port_allocate(mach_task_self(),
                                           MACH_PORT_RIGHT_RECEIVE,
                                           &s_excPort);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[sys][mach] mach_port_allocate kr=%d", kr);
        return;
    }
    kr = mach_port_insert_right(mach_task_self(), s_excPort, s_excPort,
                                 MACH_MSG_TYPE_MAKE_SEND);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[sys][mach] mach_port_insert_right kr=%d", kr);
        return;
    }

    exception_mask_t mask = EXC_MASK_BAD_ACCESS
                          | EXC_MASK_BAD_INSTRUCTION
                          | EXC_MASK_ARITHMETIC;
    kr = task_set_exception_ports(mach_task_self(),
                                  mask,
                                  s_excPort,
                                  EXCEPTION_DEFAULT,
                                  ARM_THREAD_STATE64);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[sys][mach] task_set_exception_ports kr=%d", kr);
        return;
    }

    pthread_t t = 0;
    pthread_create(&t, nullptr, KovaMach_ServerThread, nullptr);
    pthread_detach(t);

    installed = true;
    NSLog(@"[sys][mach] exception handler installed (port=%u)", s_excPort);
}
