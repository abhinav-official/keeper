#ifndef Keeper_Bridging_Header_h
#define Keeper_Bridging_Header_h

#include "Index/ORTMiniLMShim.h"
#include <libproc.h>
#include <sys/resource.h>
#include <stdint.h>

static inline int keeper_proc_pid_rss_bytes(int pid, uint64_t *rss_out) {
    rusage_info_current info;
    int rc = proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, (rusage_info_t)&info);
    if (rc == 0 && rss_out) {
        *rss_out = (uint64_t)info.ri_resident_size;
    }
    return rc;
}

#endif
