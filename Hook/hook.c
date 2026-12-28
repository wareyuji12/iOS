#include "hook.h"
#include "mach_excServer.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <mach-o/dyld_images.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <pthread.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysctl.h>

kern_return_t catch_mach_exception_raise(
    mach_port_t exception_port,
    mach_port_t thread,
    mach_port_t task,
    exception_type_t exception,
    mach_exception_data_t code,
    mach_msg_type_number_t codeCnt) {
    return KERN_FAILURE;
}


kern_return_t catch_mach_exception_raise_state_identity(
    mach_port_t exception_port,
    mach_port_t thread,
    mach_port_t task,
    exception_type_t exception,
    mach_exception_data_t code,
    mach_msg_type_number_t codeCnt,
    int *flavor,
    thread_state_t old_state,
    mach_msg_type_number_t old_stateCnt,
    thread_state_t new_state,
    mach_msg_type_number_t *new_stateCnt) {
    return KERN_FAILURE;
}

mach_port_t server;

struct hook {
    uintptr_t old;
    uintptr_t new;
};
static struct hook hooks[16];
static int active_hooks;
static pthread_mutex_t hook_lock = PTHREAD_MUTEX_INITIALIZER;

kern_return_t catch_mach_exception_raise_state(
    mach_port_t exception_port,
    exception_type_t exception,
    const mach_exception_data_t code,
    mach_msg_type_number_t codeCnt,
    int *flavor,
    const thread_state_t old_state,
    mach_msg_type_number_t old_stateCnt,
    thread_state_t new_state,
    mach_msg_type_number_t *new_stateCnt) {
    arm_thread_state64_t *old = (arm_thread_state64_t *)old_state;
    arm_thread_state64_t *new = (arm_thread_state64_t *)new_state;

    for (int i = 0; i < active_hooks; ++i) {
        if (hooks[i].old == arm_thread_state64_get_pc(*old)) {
            *new = *old;
            *new_stateCnt = old_stateCnt;
			
			// set our method to call after breakpoint trigger
            arm_thread_state64_set_pc_fptr(*new, hooks[i].new);
            return KERN_SUCCESS;
        }
    }

    return KERN_FAILURE;
}

void *exception_handler(void *unused) {
    mach_msg_server(mach_exc_server, sizeof(union __RequestUnion__catch_mach_exc_subsystem), server, MACH_MSG_OPTION_NONE);
    return NULL;
}

static void release_server_port(bool has_send_right) {
    if (has_send_right)
        mach_port_deallocate(mach_task_self(), server);
    mach_port_mod_refs(mach_task_self(), server, MACH_PORT_RIGHT_RECEIVE, -1);
}

bool hook(void *old[], void *new[], int count) {
	if (count <= 0 || count > 6) return false;
	pthread_mutex_lock(&hook_lock);
	
	static bool initialized;
	static int breakpoints;
    if (!initialized) {
		// get active breakpoints
		size_t size = sizeof(breakpoints);
		if (sysctlbyname("hw.optional.breakpoint", &breakpoints, &size, NULL, 0) != 0 || breakpoints < count)
			goto fail;
		
		// enable exception handler
		if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &server) != KERN_SUCCESS)
			goto fail;
		if (mach_port_insert_right(mach_task_self(), server, server, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS) {
			release_server_port(false);
			goto fail;
		}
		
		pthread_t thread;
		if (pthread_create(&thread, NULL, exception_handler, NULL) != 0) {
			release_server_port(true);
			goto fail;
		}
		pthread_detach(thread);
		if (task_set_exception_ports(mach_task_self(), EXC_MASK_BREAKPOINT, server,
		                             EXCEPTION_STATE | MACH_EXCEPTION_CODES, ARM_THREAD_STATE64) != KERN_SUCCESS) {
			release_server_port(true);
			goto fail;
		}

		initialized = true;
	}	
	
	int needed = 0;
	for (int i = 0; i < count; ++i) {
		if (!old[i] || !new[i]) goto fail;
		bool exists = false;
		for (int j = 0; j < active_hooks; ++j)
			if (hooks[j].old == (uintptr_t)old[i]) exists = true;
		for (int j = 0; j < i; ++j)
			if (old[j] == old[i]) exists = true;
		if (!exists) ++needed;
	}
	if (active_hooks + needed > breakpoints || active_hooks + needed > 6) goto fail;
	for (int i = 0; i < count; ++i) {
		bool exists = false;
		for (int j = 0; j < active_hooks; ++j)
			if (hooks[j].old == (uintptr_t)old[i]) exists = true;
		if (!exists)
			hooks[active_hooks++] = (struct hook){(uintptr_t)old[i], (uintptr_t)new[i]};
	}
	
	// add breakpoints
    arm_debug_state64_t state = {};
	for (int i = 0; i < active_hooks; i++) {
		// breakpoint address
		state.__bvr[i] = hooks[i].old;
		
		// ARM64 BCR control bits for an enabled instruction breakpoint;
		// hardware register value, not a game image offset.
		state.__bcr[i] = 0x1e5;
	}
	
	// setup debug mode with our breakpoints for task
    if (task_set_state(mach_task_self(), ARM_DEBUG_STATE64, (thread_state_t)&state, ARM_DEBUG_STATE64_COUNT) != KERN_SUCCESS) goto fail;
	
	thread_act_array_t threads;
	mach_msg_type_number_t thread_count = 0;
	if (task_threads(mach_task_self(), &threads, &thread_count) != KERN_SUCCESS)
		goto fail;
	bool success = true;
	
	// setup debug mode with our breakpoints for all threads
    for (mach_msg_type_number_t i = 0; i < thread_count; ++i) if (thread_set_state(threads[i], ARM_DEBUG_STATE64, (thread_state_t)&state, ARM_DEBUG_STATE64_COUNT) != KERN_SUCCESS) success = false;

	// clear
    for (mach_msg_type_number_t i = 0; i < thread_count; ++i) mach_port_deallocate(mach_task_self(), threads[i]);
    vm_deallocate(mach_task_self(), (vm_address_t)threads, thread_count * sizeof(*threads));
	
    pthread_mutex_unlock(&hook_lock);
    return success;

fail:
	pthread_mutex_unlock(&hook_lock);
	return false;
}

