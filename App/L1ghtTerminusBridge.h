#import <Foundation/Foundation.h>
#include <sys/types.h>

NS_ASSUME_NONNULL_BEGIN

/// True when machine/build is in the iOS 27 Terminus range. The exact target
/// geometry is validated by Terminus's kernelcache patchfinder before any
/// kernel write.
FOUNDATION_EXPORT BOOL L1ghtTerminusDeviceSupported(NSString *machine,
                                                 NSString *build);
FOUNDATION_EXPORT NSString *L1ghtTerminusTargetName(NSString *machine,
                                                 NSString *build);

/// Issues and consumes read-write sandbox extension tokens for the paths
/// L1ght needs, or consumes tokens cached for this boot. The Terminus
/// KRW session is torn down before this returns.
FOUNDATION_EXPORT int L1ghtTerminusPrepare(void (^ _Nullable logger)(NSString *line));
FOUNDATION_EXPORT NSString *L1ghtTerminusLastError(void);
FOUNDATION_EXPORT void L1ghtTerminusCleanup(void);

/// Groups ownership changes so a single temporary Terminus session serves
/// all APFS ownership writes in one flag update. Lazy: no kernel work happens
/// until L1ghtFileSetOwner actually needs it.
FOUNDATION_EXPORT int L1ghtTerminusWriteSessionBegin(void);
FOUNDATION_EXPORT int L1ghtTerminusWriteSessionEnd(void);

/// Sets a file's owner through the active kernel backend. DarkSword calls
/// Lara's APFS helper directly; Terminus activates only for this action and
/// tears down the KRW session when the surrounding write session ends.
FOUNDATION_EXPORT int L1ghtFileSetOwner(const char *path, uid_t uid, gid_t gid);

/// Kernel read/write hooks used by the vendored Lara helper code when the
/// Terminus backend is active.
FOUNDATION_EXPORT BOOL L1ghtTerminusIsActive(void);
FOUNDATION_EXPORT int L1ghtTerminusKRead(uint64_t address, void *buffer,
                                      size_t size);
FOUNDATION_EXPORT int L1ghtTerminusKWrite(uint64_t address, const void *buffer,
                                       size_t size);
FOUNDATION_EXPORT uint64_t L1ghtTerminusOurProc(void);
FOUNDATION_EXPORT uint64_t L1ghtTerminusOurTask(void);
FOUNDATION_EXPORT uint64_t L1ghtTerminusKernelBase(void);
FOUNDATION_EXPORT uint64_t L1ghtTerminusKernelSlide(void);

/// Unified kernel R/W facade. Uses whichever backend Prepare Access brought
/// up: Terminus (ANE KRW on iOS 27.0-27.2.1) or DarkSword/Lara (iOS 17-26).
/// Terminus sessions must be started explicitly; DarkSword is live as soon as
/// ds_run() completed during Prepare Access.
FOUNDATION_EXPORT NSString *L1ghtKernelBackendName(void);
FOUNDATION_EXPORT int L1ghtKernelSessionStart(void (^ _Nullable logger)(NSString *line));
FOUNDATION_EXPORT void L1ghtKernelSessionStop(void);
FOUNDATION_EXPORT BOOL L1ghtKernelIsActive(void);
FOUNDATION_EXPORT int L1ghtKernelProbe(void);
FOUNDATION_EXPORT int L1ghtKernelRead64(uint64_t address, uint64_t * _Nullable value);
FOUNDATION_EXPORT int L1ghtKernelWrite64(uint64_t address, uint64_t value);
FOUNDATION_EXPORT int L1ghtKernelReadBuffer(uint64_t address, void *buffer, size_t size);
FOUNDATION_EXPORT int L1ghtKernelWriteBuffer(uint64_t address, const void *buffer, size_t size);

/// Temporarily opens Terminus's acknowledged bulk read session around a
/// RemoteCall operation and closes it afterwards (restoring the kernel's
/// global host_vm_info64 cache that the bulk session freezes). Nested calls
/// are reference-counted.
FOUNDATION_EXPORT int L1ghtKernelFastIOBegin(void);
FOUNDATION_EXPORT int L1ghtKernelFastIOEnd(void);
FOUNDATION_EXPORT NSString *L1ghtKernelProfileDescription(void);
FOUNDATION_EXPORT NSString *L1ghtKernelInfoSummary(void);
FOUNDATION_EXPORT uint64_t L1ghtKernelBaseAddress(void);
FOUNDATION_EXPORT uint64_t L1ghtKernelSlideValue(void);
FOUNDATION_EXPORT uint64_t L1ghtKernelOurProc(void);
FOUNDATION_EXPORT uint64_t L1ghtKernelOurTask(void);

NS_ASSUME_NONNULL_END
