#import "L1ghtTerminusBridge.h"

#import "apfs.h"
#import "darksword.h"
#import "krw.h"
#import "offsets.h"
#import "sandbox_token.h"
#import "target_profile.h"

#import <Foundation/Foundation.h>
#include <mach/mach.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <unistd.h>

extern int64_t sandbox_extension_consume(const char *token);

static BOOL gTerminusMode;
static BOOL gBackendActive;
static BOOL gFastSessionOpen;
static int gWriteSessionDepth;
static int gFastIORefs;
static uint64_t gOurProc;
static uint64_t gOurTask;
static uint64_t gKernelBase;
static uint64_t gKernelSlide;
static NSString *gLastError = @"";

static NSString *FFSysctlString(const char *name) {
    size_t size = 0;
    if (sysctlbyname(name, NULL, &size, NULL, 0) != 0 || size < 2) {
        return @"";
    }
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (sysctlbyname(name, data.mutableBytes, &size, NULL, 0) != 0) {
        return @"";
    }
    return [NSString stringWithUTF8String:data.bytes] ?: @"";
}

static void FFSetError(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    gLastError = message ?: @"unknown Terminus error";
}

static void FFSetErrorFromKRW(NSString *prefix) {
    NSString *detail = krw_last_error();
    FFSetError(@"%@: %@", prefix,
               detail.length ? detail : @"unknown Terminus error");
}

static void FFLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *path = [NSHomeDirectory()
        stringByAppendingPathComponent:@"Documents/l1ght-terminus.log"];
    NSString *entry = [NSString stringWithFormat:@"%@ %@\n",
        [NSDate date], line ?: @""];
    NSData *data = [entry dataUsingEncoding:NSUTF8StringEncoding];
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files fileExistsAtPath:path]) {
        [files createFileAtPath:path contents:nil attributes:nil];
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    @try {
        [handle seekToEndOfFile];
        [handle writeData:data];
        [handle closeFile];
    } @catch (__unused NSException *exception) {
    }
}

static NSURL *FFDocumentsURL(NSString *name) {
    NSURL *documents = [NSFileManager.defaultManager
        URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask]
        .firstObject;
    return [documents URLByAppendingPathComponent:name];
}

static NSString *FFBootIdentity(void) {
    NSString *session = FFSysctlString("kern.bootsessionuuid");
    if (session.length) return session;
    struct timeval boot = {0};
    size_t size = sizeof(boot);
    if (sysctlbyname("kern.boottime", &boot, &size, NULL, 0) != 0) return nil;
    return [NSString stringWithFormat:@"boot-%lld-%06d",
        (long long)boot.tv_sec, (int)boot.tv_usec];
}

static NSString *FFBulkMarkerString(void) {
    return [NSHomeDirectory()
        stringByAppendingPathComponent:@"Documents/terminus_bulk_session.open"];
}

static NSDate *FFBootDate(void) {
    struct timeval boot = {0};
    size_t size = sizeof(boot);
    if (sysctlbyname("kern.boottime", &boot, &size, NULL, 0) != 0 ||
        boot.tv_sec <= 0) {
        return nil;
    }
    return [NSDate dateWithTimeIntervalSince1970:
        (NSTimeInterval)boot.tv_sec + (NSTimeInterval)boot.tv_usec / 1e6];
}

static BOOL FFAdmitBulkMarker(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *path = FFBulkMarkerString();
    if (![files fileExistsAtPath:path]) return YES;

    NSDictionary *attributes = [files attributesOfItemAtPath:path error:nil];
    NSDate *modified = attributes[NSFileModificationDate];
    NSDate *boot = FFBootDate();
    BOOL sameBoot = YES;
    if (modified && boot) {
        sameBoot = [modified compare:boot] != NSOrderedAscending;
    } else {
        NSString *current = FFBootIdentity();
        NSString *recorded = [[NSString stringWithContentsOfFile:path
                                                        encoding:NSUTF8StringEncoding
                                                           error:nil]
            stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceAndNewlineCharacterSet];
        sameBoot = !(current.length && recorded.length &&
                     ![current isEqualToString:recorded]);
    }
    if (sameBoot) {
        FFSetError(@"A previous Terminus bulk session did not close; reboot before retrying.");
        return NO;
    }
    NSError *removeError = nil;
    if (![files removeItemAtPath:path error:&removeError]) {
        FFSetError(@"Could not clear stale Terminus session marker: %@",
                   removeError.localizedDescription ?: @"unknown error");
        return NO;
    }
    return YES;
}

static BOOL FFWriteBulkMarker(void) {
    NSString *bootID = FFBootIdentity() ?: @"unknown";
    NSError *writeError = nil;
    if (![bootID writeToFile:FFBulkMarkerString()
                  atomically:YES
                    encoding:NSUTF8StringEncoding
                       error:&writeError]) {
        FFSetError(@"Could not write Terminus session marker: %@",
                   writeError.localizedDescription ?: @"unknown error");
        return NO;
    }
    return YES;
}

static void FFRemoveBulkMarker(void) {
    [[NSFileManager defaultManager] removeItemAtPath:FFBulkMarkerString()
                                               error:nil];
}

static BOOL FFCanWriteOutsideContainer(void) {
    int fd = open("/var/mobile/.l1ght_sbx_check",
                  O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return NO;
    close(fd);
    unlink("/var/mobile/.l1ght_sbx_check");
    return YES;
}

static BOOL FFConsumeTokens(NSDictionary<NSString *, NSString *> *tokens) {
    if (![tokens isKindOfClass:NSDictionary.class] || !tokens.count) return NO;
    BOOL any = NO;
    for (NSString *path in tokens) {
        NSString *token = tokens[path];
        if (![token isKindOfClass:NSString.class] || token.length == 0) continue;
        int64_t handle = sandbox_extension_consume(token.UTF8String);
        any = any || handle >= 0;
    }
    return any && FFCanWriteOutsideContainer();
}

static BOOL FFTryConsumeCachedTokens(void) {
    NSDictionary *cache = [NSDictionary dictionaryWithContentsOfURL:
        FFDocumentsURL(@".terminus_tokens")];
    NSString *boot = FFBootIdentity();
    NSDictionary *tokens = cache[@"tokens"];
    if (!boot.length || ![cache[@"boot"] isEqual:boot] ||
        ![tokens isKindOfClass:NSDictionary.class] || !tokens.count) {
        return NO;
    }
    return FFConsumeTokens(tokens);
}

/// Pointer strip used by Terminus's token walker. It preserves the kernel
/// pointer's address-width/tag layout.
static uint64_t FFStrip(uint64_t pointer) {
    register uint64_t address __asm__("x0") = pointer;
    __asm__(".long 0xdac147e0" : "+r"(address)); // XPACD X0
    return address;
}

static BOOL FFIsKernelPointer(uint64_t pointer) {
    uint64_t untagged = pointer | 0x0f00000000000000ULL;
    return untagged >= 0xfffffe0000000000ULL &&
        untagged < 0xfffffffffffff000ULL;
}

static BOOL FFResolveSelfProcess(KRWProcessLayout *layoutOut) {
    KRWInfo info = krw_info();
    KRWProcessLayout layout = {0};
    if (!krw_is_ready() || !krw_process_layout(&layout)) {
        FFSetError(@"Terminus process layout is unavailable.");
        return NO;
    }
    uint64_t raw = 0;
    if (krw_kreadbuf(layout.allproc + info.kernelSlide, &raw, sizeof(raw)) !=
        KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus could not read allproc");
        return NO;
    }
    uint64_t proc = FFStrip(raw);
    const int32_t wanted = (int32_t)getpid();
    for (unsigned index = 0; proc && index < 4096; ++index) {
        if (!FFIsKernelPointer(proc)) break;
        int32_t pid = -1;
        if (krw_kreadbuf(proc + layout.procPidOffset, &pid, sizeof(pid)) !=
            KRWStatusOK) {
            FFSetErrorFromKRW(@"Terminus could not read process PID");
            return NO;
        }
        if (pid == wanted) {
            gOurProc = proc;
            gOurTask = proc + 0x768;
            if (layoutOut) *layoutOut = layout;
            return YES;
        }
        if (krw_kreadbuf(proc, &raw, sizeof(raw)) != KRWStatusOK) {
            FFSetErrorFromKRW(@"Terminus could not read process list link");
            return NO;
        }
        uint64_t next = FFStrip(raw);
        if (!next || next == proc) break;
        proc = next;
    }
    FFSetError(@"Terminus could not locate the current process in allproc.");
    return NO;
}

static void FFInstallKernelGlobals(const KRWProcessLayout *layout) {
    // Struct offsets consumed by Lara's apfs helper on this exact 27.x layout.
    // proc->p_fd + fd_ofiles is proc+0xf8, matching the Terminus socket
    // carrier's process file-table access.
    off_proc_p_list_le_next = 0x0;
    off_proc_p_list_le_prev = 0x8;
    off_proc_p_proc_ro = layout ? layout->procROOffset : 0x18;
    off_proc_p_pid = layout ? layout->procPidOffset : 0x60;
    off_proc_p_fd = 0xd0;
    off_proc_p_name = 0x57d;
    off_proc_ro_pr_task = 0x8;
    off_proc_ro_p_ucred = layout ? layout->procROCredOffset : 0x30;
    off_ucred_cr_label = layout ? layout->credLabelOffset : 0x78;
    off_task_itk_space = 0x310;
    off_task_map = 0x28;
    off_task_threads_next = 0x50;
    off_filedesc_fd_ofiles = 0x28;
    off_filedesc_fd_cdir = 0x48;
    off_fileproc_fp_glob = 0x10;
    off_fileglob_fg_data = 0x38;
    off_vnode_v_ncchildren_tqh_first = 0x30;
    off_vnode_v_nclinks_lh_first = 0x40;
    off_vnode_v_parent = 0xc0;
    off_vnode_v_data = 0xe0;
    off_vnode_v_name = 0xb8;
    off_vnode_v_mount = 0xd8;
    off_namecache_nc_vp = 0x50;
    off_namecache_nc_child_tqe_next = 0x10;
    off_label_l_perpolicy_amfi = 0x8;
    off_label_l_perpolicy_sandbox = layout ? layout->labelSandboxOffset : 0x10;
    if (layout) {
        // Set the sandbox/policy constants too, in case a helper consults them.
        VM_MIN_KERNEL_ADDRESS = 0xfffffe0000000000ULL;
        VM_MAX_KERNEL_ADDRESS = 0xfffffe8fffffffffULL;
        t1sz_boot = 0x16;
        pac_mask = ~((1ULL << (64 - t1sz_boot)) - 1ULL);
    }
}

static BOOL FFIsStableSocketCarrier(void) {
    KRWInfo info = krw_info();
    return info.primitiveReadSize == sizeof(uint64_t) &&
        info.sourceGuardSize == 0;
}

static int FFBeginFastIO(void) {
    if (!gBackendActive || !krw_is_ready()) {
        FFSetError(@"Terminus backend is not initialized.");
        return -1;
    }
    if (gFastSessionOpen) return 0;
    if (FFIsStableSocketCarrier()) return 0;
    if (!FFAdmitBulkMarker()) return -1;
    if (!FFWriteBulkMarker()) return -1;
    int status = krw_kread_bulk_session_begin();
    if (status != KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus bulk session begin failed");
        return status;
    }
    gFastSessionOpen = YES;
    gLastError = @"";
    return 0;
}

static int FFEndFastIO(void) {
    if (!gFastSessionOpen) return 0;
    int status = krw_kread_bulk_session_end();
    if (status != KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus bulk session cleanup failed");
        return status;
    }
    gFastSessionOpen = NO;
    FFRemoveBulkMarker();
    gLastError = @"";
    return 0;
}

int L1ghtKernelFastIOBegin(void) {
    if (!(gBackendActive && krw_is_ready())) {
        if (!gTerminusMode) return KRWStatusNotReady;
        int startStatus = L1ghtKernelSessionStart(nil);
        if (startStatus != 0) return startStatus;
    }
    if (!gBackendActive || !krw_is_ready()) return KRWStatusNotReady;
    if (gFastSessionOpen) {
        gFastIORefs++;
        return KRWStatusOK;
    }
    int status = FFBeginFastIO();
    if (status == KRWStatusOK) gFastIORefs = 1;
    return status;
}

int L1ghtKernelFastIOEnd(void) {
    if (!gFastSessionOpen) {
        gFastIORefs = 0;
        return KRWStatusOK;
    }
    if (gFastIORefs > 1) {
        gFastIORefs--;
        return KRWStatusOK;
    }
    gFastIORefs = 0;
    return FFEndFastIO();
}

static void FFDeactivateKRW(void);

static int FFActivateKRW(void) {
    if (gBackendActive && krw_is_ready()) return 0;
    if (!gTerminusMode) {
        FFSetError(@"Terminus is not active for this device.");
        return -1;
    }
    int status = krw_init(nil);
    if (status == KRWStatusSlideStaged) status = krw_init(nil);
    if (status != KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus reinitialization failed");
        return status;
    }
    gBackendActive = YES;
    // Walk allproc with a temporary fast bulk session, then close it before
    // returning. Leaving the bulk session open freezes the kernel's global
    // host_vm_info64 cache and destabilises SpringBoard.
    BOOL openedForWalk = NO;
    if (!gFastSessionOpen) {
        if (FFBeginFastIO() != 0) {
            FFLog(@"activate fast-io begin failed: %@", gLastError);
            FFDeactivateKRW();
            return -1;
        }
        openedForWalk = YES;
    }
    KRWProcessLayout layout = {0};
    if (!FFResolveSelfProcess(&layout)) {
        if (openedForWalk) FFEndFastIO();
        FFLog(@"activate self-proc resolve failed: %@", gLastError);
        FFDeactivateKRW();
        return -1;
    }
    if (openedForWalk) FFEndFastIO();
    KRWInfo info = krw_info();
    gKernelBase = info.kernelBase;
    gKernelSlide = info.kernelSlide;
    FFInstallKernelGlobals(&layout);
    return 0;
}

static void FFDeactivateKRW(void) {
    gFastIORefs = 0;
    if (gFastSessionOpen) FFEndFastIO();
    if (krw_is_ready()) {
        int status = krw_deinit();
        if (status != KRWStatusOK) FFSetErrorFromKRW(@"Terminus cleanup failed");
    }
    gBackendActive = NO;
    gFastSessionOpen = NO;
    gOurProc = 0;
    gOurTask = 0;
    gKernelBase = 0;
    gKernelSlide = 0;
}

static BOOL FFAttemptsAllowed(NSInteger *attemptsOut, NSString *stamp,
                              NSURL *attemptsURL) {
    NSString *saved = [[NSString stringWithContentsOfURL:attemptsURL
                                                encoding:NSUTF8StringEncoding
                                                   error:nil]
        stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSArray<NSString *> *parts = saved.length ?
        [saved componentsSeparatedByString:@" "] : @[];
    NSInteger attempts = (parts.count == 2 && [parts[1] isEqualToString:stamp]) ?
        parts[0].integerValue : 0;
    if (attempts >= 2) {
        FFSetError(@"disabled: %ld earlier Terminus runs did not finish. Reboot or delete Documents/.terminus_attempts to try again.",
                   (long)attempts);
        return NO;
    }
    if (attemptsOut) *attemptsOut = attempts;
    return YES;
}

static void FFSetAttempts(NSURL *attemptsURL, NSInteger count, NSString *stamp,
                          BOOL armed) {
    if (armed) {
        NSString *text = [NSString stringWithFormat:@"%ld %@\n",
            (long)count, stamp];
        [text writeToURL:attemptsURL atomically:YES
                encoding:NSUTF8StringEncoding error:nil];
    } else {
        [NSFileManager.defaultManager removeItemAtURL:attemptsURL error:nil];
    }
}

BOOL L1ghtTerminusDeviceSupported(NSString *machine, NSString *build) {
    if (![machine hasPrefix:@"iPhone"] && ![machine hasPrefix:@"iPad"]) {
        return NO;
    }
    if (build.length == 0) return NO;
    // 27.0-27.2.1 release builds are 24A/24B. Beta suffixes are handled by
    // Terminus's own geometry check and fail closed if unsupported.
    return [build hasPrefix:@"24A"] || [build hasPrefix:@"24B"];
}

NSString *L1ghtTerminusTargetName(NSString *machine, NSString *build) {
    const KRWTargetProfile *profile =
        KRWTargetProfileFind(machine, build);
    if (profile) return KRWTargetProfileName(profile);
    return [NSString stringWithFormat:@"%@-%@",
        machine.lowercaseString ?: @"", build ?: @""];
}

int L1ghtTerminusPrepare(void (^ _Nullable logger)(NSString *line)) {
    NSString *machine = FFSysctlString("hw.machine");
    NSString *build = FFSysctlString("kern.osversion");
    if (!L1ghtTerminusDeviceSupported(machine, build)) {
        FFSetError(@"Unsupported Terminus target %@/%@.",
                   machine.length ? machine : @"?",
                   build.length ? build : @"?");
        return KRWStatusPrimitiveFailed;
    }
    if (!FFAdmitBulkMarker()) return KRWStatusPrimitiveFailed;
    if (FFTryConsumeCachedTokens()) {
        gTerminusMode = YES;
        gLastError = @"";
        return KRWStatusOK;
    }

    NSURL *attemptsURL = FFDocumentsURL(@".terminus_attempts");
    NSString *stamp = [@(__DATE__ "_" __TIME__)
        stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    NSInteger attempts = 0;
    if (!FFAttemptsAllowed(&attempts, stamp, attemptsURL)) {
        return KRWStatusPrimitiveFailed;
    }
    FFSetAttempts(attemptsURL, attempts + 1, stamp, YES);

    krw_log_block_t krwLogger = [^(NSString *line) {
        if (logger) logger(line);
        if ([line containsString:@"KASLR KERNELCACHE downloading"]) {
            FFSetAttempts(attemptsURL, attempts + 1, stamp, NO);
        } else if ([line containsString:@"KASLR KERNELCACHE downloaded"] ||
                   [line containsString:@"KASLR KERNELCACHE download failed"]) {
            FFSetAttempts(attemptsURL, attempts + 1, stamp, YES);
        }
    } copy];

    int status = krw_init(krwLogger);
    if (status == KRWStatusSlideStaged) status = krw_init(krwLogger);
    if (status != KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus initialization failed");
        FFSetAttempts(attemptsURL, 0, stamp, NO);
        return status;
    }

    NSString *failure = nil;
    NSDictionary<NSString *, NSString *> *tokens =
        krw_sandbox_issue_tokens(@[@"/", @"/private/var"], krwLogger,
                                 &failure);
    int closeStatus = krw_deinit();
    if (closeStatus != KRWStatusOK) {
        FFSetErrorFromKRW(@"Terminus cleanup failed after token issue");
    }
    FFSetAttempts(attemptsURL, 0, stamp, NO);
    if (!tokens.count) {
        FFSetError(@"No sandbox tokens issued: %@",
                   failure ?: @"Terminus failed to issue tokens");
        return KRWStatusPrimitiveFailed;
    }

    NSString *boot = FFBootIdentity();
    if (boot.length) {
        NSDictionary *cache = @{@"boot": boot, @"tokens": tokens};
        NSData *plist = [NSPropertyListSerialization
            dataWithPropertyList:cache
                          format:NSPropertyListBinaryFormat_v1_0
                         options:0 error:nil];
        if (plist) {
            [plist writeToURL:FFDocumentsURL(@".terminus_tokens")
                   atomically:YES];
        }
    }

    if (!FFConsumeTokens(tokens)) {
        FFSetError(@"Terminus tokens were issued but the sandbox stayed closed.");
        return KRWStatusPrimitiveFailed;
    }
    gTerminusMode = YES;
    gLastError = @"";
    return KRWStatusOK;
}

NSString *L1ghtTerminusLastError(void) {
    return gLastError.length ? gLastError : @"unknown Terminus error";
}

void L1ghtTerminusCleanup(void) {
    gWriteSessionDepth = 0;
    FFDeactivateKRW();
}

int L1ghtTerminusWriteSessionBegin(void) {
    if (!gTerminusMode) return 0;
    ++gWriteSessionDepth;
    return 0;
}

int L1ghtTerminusWriteSessionEnd(void) {
    if (!gTerminusMode) return 0;
    if (gWriteSessionDepth > 0) --gWriteSessionDepth;
    if (gWriteSessionDepth == 0 && gBackendActive) {
        int endStatus = FFEndFastIO();
        FFDeactivateKRW();
        return endStatus;
    }
    return 0;
}

BOOL L1ghtTerminusIsActive(void) {
    return gBackendActive && krw_is_ready();
}

int L1ghtTerminusKRead(uint64_t address, void *buffer, size_t size) {
    if (!L1ghtTerminusIsActive()) return KRWStatusNotReady;
    int status = krw_kreadbuf(address, buffer, size);
    if (status != KRWStatusOK) FFSetErrorFromKRW(@"Terminus kernel read failed");
    return status;
}

int L1ghtTerminusKWrite(uint64_t address, const void *buffer, size_t size) {
    if (!L1ghtTerminusIsActive()) return KRWStatusNotReady;
    int status = krw_kwritebuf(address, buffer, size);
    if (status != KRWStatusOK) FFSetErrorFromKRW(@"Terminus kernel write failed");
    return status;
}

uint64_t L1ghtTerminusOurProc(void) {
    return L1ghtTerminusIsActive() ? gOurProc : 0;
}

uint64_t L1ghtTerminusOurTask(void) {
    return L1ghtTerminusIsActive() ? gOurTask : 0;
}

uint64_t L1ghtTerminusKernelBase(void) {
    return L1ghtTerminusIsActive() ? gKernelBase : 0;
}

uint64_t L1ghtTerminusKernelSlide(void) {
    return L1ghtTerminusIsActive() ? gKernelSlide : 0;
}

int L1ghtFileSetOwner(const char *path, uid_t uid, gid_t gid) {
    if (!gTerminusMode) {
        return apfs_own(path, uid, gid);
    }
    BOOL standalone = gWriteSessionDepth == 0;
    FFLog(@"owner start path=%s uid=%u gid=%u depth=%d active=%d",
          path ?: "?", uid, gid, gWriteSessionDepth, gBackendActive);
    if (FFActivateKRW() != 0) {
        FFLog(@"owner activate failed: %@", gLastError);
        return -1;
    }
    if (FFBeginFastIO() != 0) {
        FFLog(@"owner fast-io begin failed: %@", gLastError);
        if (standalone) FFDeactivateKRW();
        return -1;
    }
    gLastError = @"";
    int ownerStatus = apfs_own(path, uid, gid);
    if (ownerStatus != 0) {
        FFSetError(@"APFS ownership helper failed for %s (uid=%u gid=%u)%@",
                   path ?: "?", uid, gid,
                   gLastError.length ? [NSString stringWithFormat:@": %@", gLastError] : @"");
        FFLog(@"owner apfs failed: %@", gLastError);
    } else {
        gLastError = @"";
        FFLog(@"owner ok path=%s uid=%u gid=%u", path ?: "?", uid, gid);
    }
    if (standalone) {
        int endStatus = FFEndFastIO();
        FFDeactivateKRW();
        if (endStatus != 0) return -1;
    }
    return ownerStatus;
}

#pragma mark - Unified kernel R/W facade (Terminus + DarkSword)

static BOOL L1ghtDarkSwordReady(void) {
    return ds_is_ready();
}

NSString *L1ghtKernelBackendName(void) {
    if (gTerminusMode) return @"Terminus (ANE)";
    if (L1ghtDarkSwordReady()) return @"DarkSword / Lara";
    return @"Not prepared";
}

int L1ghtKernelSessionStart(void (^ _Nullable logger)(NSString *line)) {
    if (gTerminusMode) {
        if (gBackendActive && krw_is_ready()) {
            if (logger) logger(@"Terminus kernel session already active");
            return KRWStatusOK;
        }
        int status = FFActivateKRW();
        if (status != 0) {
            if (!gLastError.length) FFSetErrorFromKRW(@"Terminus kernel session failed");
            if (logger) logger(gLastError);
            return status;
        }
        if (logger) {
            logger([NSString stringWithFormat:
                @"Terminus kernel session active (base=0x%016llx slide=0x%016llx)",
                gKernelBase, gKernelSlide]);
        }
        return KRWStatusOK;
    }
    if (L1ghtDarkSwordReady()) {
        if (logger) {
            logger([NSString stringWithFormat:
                @"DarkSword kernel session active (base=0x%016llx slide=0x%016llx)",
                ds_get_kernel_base(), ds_get_kernel_slide()]);
        }
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    if (logger) logger(gLastError);
    return -1;
}

void L1ghtKernelSessionStop(void) {
    if (gTerminusMode && (gBackendActive || krw_is_ready())) {
        FFDeactivateKRW();
    }
    // DarkSword's kernel R/W stays live for the process lifetime once ds_run
    // succeeded; there is no separate teardown in the vendored Lara path.
}

BOOL L1ghtKernelIsActive(void) {
    if (gTerminusMode) return gBackendActive && krw_is_ready();
    return L1ghtDarkSwordReady();
}

int L1ghtKernelProbe(void) {
    if (gTerminusMode) {
        if (!(gBackendActive && krw_is_ready())) {
            FFSetError(@"Start the Terminus kernel session first.");
            return KRWStatusNotReady;
        }
        int status = krw_run_probe();
        if (status != KRWStatusOK) FFSetErrorFromKRW(@"Terminus probe failed");
        return status;
    }
    if (L1ghtDarkSwordReady()) {
        uint64_t base = ds_get_kernel_base();
        if (!base) {
            FFSetError(@"DarkSword did not report a kernel base.");
            return -1;
        }
        uint32_t magic = 0;
        ds_kreadbuf(base, &magic, sizeof(magic));
        if (!magic) {
            FFSetError(@"DarkSword kernel base read returned zero.");
            return -1;
        }
        gLastError = @"";
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    return -1;
}

int L1ghtKernelRead64(uint64_t address, uint64_t * _Nullable value) {
    if (gTerminusMode) {
        if (!(gBackendActive && krw_is_ready())) {
            FFSetError(@"Start the Terminus kernel session first.");
            return KRWStatusNotReady;
        }
        uint64_t result = 0;
        int status = krw_kreadbuf(address, &result, sizeof(result));
        if (status != KRWStatusOK) {
            FFSetErrorFromKRW(@"Terminus kernel read failed");
            return status;
        }
        if (value) *value = result;
        return KRWStatusOK;
    }
    if (L1ghtDarkSwordReady()) {
        uint64_t result = 0;
        ds_kreadbuf(address, &result, sizeof(result));
        if (value) *value = result;
        gLastError = @"";
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    return -1;
}

int L1ghtKernelWrite64(uint64_t address, uint64_t value) {
    if (gTerminusMode) {
        if (!(gBackendActive && krw_is_ready())) {
            FFSetError(@"Start the Terminus kernel session first.");
            return KRWStatusNotReady;
        }
        int status = krw_kwritebuf(address, &value, sizeof(value));
        if (status != KRWStatusOK) {
            FFSetErrorFromKRW(@"Terminus kernel write failed");
            return status;
        }
        return KRWStatusOK;
    }
    if (L1ghtDarkSwordReady()) {
        ds_kwritebuf(address, &value, sizeof(value));
        gLastError = @"";
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    return -1;
}

int L1ghtKernelReadBuffer(uint64_t address, void *buffer, size_t size) {
    if (size == 0) return KRWStatusOK;
    if (!buffer) return KRWStatusInvalidArgument;
    if (gTerminusMode) {
        if (!(gBackendActive && krw_is_ready())) {
            FFSetError(@"Start the Terminus kernel session first.");
            return KRWStatusNotReady;
        }
        uint8_t *dst = (uint8_t *)buffer;
        const size_t pageSize = (size_t)vm_page_size ?: 0x4000;
        for (size_t off = 0; off < size; ) {
            uint64_t at = address + off;
            size_t chunk = size - off < 8 ? size - off : 8;
            size_t toPageEnd = pageSize - (size_t)(at & (pageSize - 1));
            if (chunk > toPageEnd) chunk = toPageEnd;
            int status = krw_kreadbuf(at, dst + off, chunk);
            if (status != KRWStatusOK) {
                FFSetErrorFromKRW(@"Terminus kernel read failed");
                memset(buffer, 0, size);
                return status;
            }
            off += chunk;
        }
        return KRWStatusOK;
    }
    if (L1ghtDarkSwordReady()) {
        ds_kreadbuf(address, buffer, size);
        gLastError = @"";
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    return -1;
}

int L1ghtKernelWriteBuffer(uint64_t address, const void *buffer, size_t size) {
    if (size == 0) return KRWStatusOK;
    if (!buffer) return KRWStatusInvalidArgument;
    if (gTerminusMode) {
        if (!(gBackendActive && krw_is_ready())) {
            FFSetError(@"Start the Terminus kernel session first.");
            return KRWStatusNotReady;
        }
        const uint8_t *src = (const uint8_t *)buffer;
        const size_t pageSize = (size_t)vm_page_size ?: 0x4000;
        for (size_t off = 0; off < size; ) {
            uint64_t at = address + off;
            size_t chunk = size - off < 8 ? size - off : 8;
            size_t toPageEnd = pageSize - (size_t)(at & (pageSize - 1));
            if (chunk > toPageEnd) chunk = toPageEnd;
            int status = krw_kwritebuf(at, src + off, chunk);
            if (status != KRWStatusOK) {
                FFSetErrorFromKRW(@"Terminus kernel write failed");
                return status;
            }
            off += chunk;
        }
        return KRWStatusOK;
    }
    if (L1ghtDarkSwordReady()) {
        ds_kwritebuf(address, buffer, size);
        gLastError = @"";
        return 0;
    }
    FFSetError(@"No kernel backend is ready. Prepare Access first.");
    return -1;
}

NSString *L1ghtKernelProfileDescription(void) {
    if (gTerminusMode) {
        NSString *machine = FFSysctlString("hw.machine");
        NSString *build = FFSysctlString("kern.osversion");
        const KRWTargetProfile *profile = KRWTargetProfileFind(machine, build);
        if (profile) return KRWTargetProfileName(profile);
        return [NSString stringWithFormat:@"KPF dynamic profile (%@)",
            KRWTargetIdentifier(machine, build)];
    }
    if (L1ghtDarkSwordReady()) return @"DarkSword / Lara (build kernelcache offsets)";
    return @"Not prepared";
}

uint64_t L1ghtKernelBaseAddress(void) {
    if (gTerminusMode) return (gBackendActive && krw_is_ready()) ? gKernelBase : 0;
    return L1ghtDarkSwordReady() ? ds_get_kernel_base() : 0;
}

uint64_t L1ghtKernelSlideValue(void) {
    if (gTerminusMode) return (gBackendActive && krw_is_ready()) ? gKernelSlide : 0;
    return L1ghtDarkSwordReady() ? ds_get_kernel_slide() : 0;
}

uint64_t L1ghtKernelOurProc(void) {
    if (gTerminusMode) return (gBackendActive && krw_is_ready()) ? gOurProc : 0;
    return L1ghtDarkSwordReady() ? ds_get_our_proc() : 0;
}

uint64_t L1ghtKernelOurTask(void) {
    if (gTerminusMode) return (gBackendActive && krw_is_ready()) ? gOurTask : 0;
    return L1ghtDarkSwordReady() ? ds_get_our_task() : 0;
}

NSString *L1ghtKernelInfoSummary(void) {
    if (!L1ghtKernelIsActive()) return @"Kernel session is not active.";
    NSMutableString *out = [NSMutableString string];
    if (gTerminusMode) {
        KRWInfo info = krw_info();
        [out appendFormat:@"backend: Terminus (ANE)\n"];
        [out appendFormat:@"kernelBase: 0x%016llx\n", info.kernelBase];
        [out appendFormat:@"kernelSlide: 0x%016llx\n", info.kernelSlide];
        [out appendFormat:@"capabilities: 0x%016llx\n", info.capabilities];
        [out appendFormat:@"readable: 0x%llx + 0x%llx\n", info.readableBase, info.readableSize];
        [out appendFormat:@"readWidth: %zu  guard: %zu  bulkWindow: %zu\n",
            info.primitiveReadSize, info.sourceGuardSize, info.bulkReadWindowSize];
        [out appendFormat:@"ourProc: 0x%016llx  ourTask: 0x%016llx\n", gOurProc, gOurTask];
    } else if (L1ghtDarkSwordReady()) {
        [out appendFormat:@"backend: DarkSword / Lara\n"];
        [out appendFormat:@"kernelBase: 0x%016llx\n", ds_get_kernel_base()];
        [out appendFormat:@"kernelSlide: 0x%016llx\n", ds_get_kernel_slide()];
        [out appendFormat:@"ourProc: 0x%016llx  ourTask: 0x%016llx\n",
            ds_get_our_proc(), ds_get_our_task()];
    }
    return out;
}
