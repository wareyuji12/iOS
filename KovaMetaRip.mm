// ============================================================================
// KovaMetaRip — grabs the DECRYPTED IL2CPP global-metadata from codm's live
// memory and saves it as a file + auto-pops a share sheet so the user can
// route it into Files app → Downloads.
//
// Why this works: CODM decrypts global-metadata.dat in its OWN process at
// il2cpp_init. We run INSIDE codm → we see the plaintext. Scan for magic
// bytes AF 1B B1 FA (standard IL2CPP sanity value), read header to get
// full length, copy, save.
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "KovaMetaRip.h"
#include <mach/mach.h>
#include <string.h>
#include <stdlib.h>

// <mach/mach_vm.h> is macOS-only; declare what we use.
extern "C" {
typedef uint64_t mach_vm_address_t;
typedef uint64_t mach_vm_size_t;
kern_return_t mach_vm_read_overwrite(vm_map_t, mach_vm_address_t, mach_vm_size_t,
                                      mach_vm_address_t, mach_vm_size_t*);
kern_return_t mach_vm_region(vm_map_t, mach_vm_address_t*, mach_vm_size_t*,
                              vm_region_flavor_t, vm_region_info_t,
                              mach_msg_type_number_t*, mach_port_t*);
}

static const uint32_t KOVA_IL2CPP_MAGIC = 0xFAB11BAF;  // AF 1B B1 FA (LE)

// Standard Il2CppGlobalMetadataHeader (first 16 bytes we need):
//   int32_t sanity;    // = 0xFAB11BAF
//   int32_t version;   // metadata version (24, 27, 29, …)
//   int32_t stringLiteralOffset;
//   int32_t stringLiteralSize;
//   … more offsets/sizes follow; the LAST size field + its offset gives
//   us the total blob length. We walk the header to find the farthest end.

static size_t KovaMetaRip_ScanRegionForMetadata(uintptr_t base,
                                                  size_t     size,
                                                  uintptr_t* outFound,
                                                  size_t*    outBlobLen)
{
    // Read the whole region page-by-page, looking for magic at 4-byte alignment.
    const size_t page = 0x4000;
    uint8_t buf[0x4000];
    for (uintptr_t off = 0; off + 256 < size; off += page) {
        mach_vm_size_t got = 0;
        kern_return_t kr = mach_vm_read_overwrite(mach_task_self(),
                                                   base + off,
                                                   page,
                                                   (mach_vm_address_t)buf,
                                                   &got);
        if (kr != KERN_SUCCESS || got < 256) continue;

        for (size_t i = 0; i + 256 < got; i += 4) {
            uint32_t m = *(uint32_t*)(buf + i);
            if (m != KOVA_IL2CPP_MAGIC) continue;

            // Sanity: version right after must be a plausible metadata version
            uint32_t ver = *(uint32_t*)(buf + i + 4);
            if (ver < 15 || ver > 40) continue;

            // Walk the header to find the farthest offset+size pair = total
            // blob length. Header layout after magic+version is pairs of
            // (int32 offset, int32 size) up to ~32 pairs. Scan 256 bytes.
            uint32_t maxEnd = 0;
            for (int k = 2; k < 60; k += 2) {
                uint32_t o = *(uint32_t*)(buf + i + k * 4);
                uint32_t s = *(uint32_t*)(buf + i + k * 4 + 4);
                if (o < 0x100 || o > 0x20000000) continue;
                if (s == 0 || s > 0x20000000) continue;
                uint32_t end = o + s;
                if (end > maxEnd && end < 0x20000000) maxEnd = end;
            }
            if (maxEnd < 0x200 || maxEnd > 0x08000000) continue;

            *outFound   = base + off + i;
            *outBlobLen = maxEnd;
            return maxEnd;
        }
    }
    return 0;
}

static void KovaMetaRip_PresentShareSheet(NSURL* fileURL) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        UIWindowScene *scene = nil;
        for (UIScene *s in app.connectedScenes) {
            if ([s isKindOfClass:UIWindowScene.class] &&
                s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene*)s;
                break;
            }
        }
        UIWindow *root = nil;
        for (UIWindow *w in (scene ? scene.windows : app.windows)) {
            if (w.isKeyWindow) { root = w; break; }
        }
        if (!root) root = app.windows.firstObject;
        UIViewController *vc = root.rootViewController;
        if (!vc) return;

        UIActivityViewController *share =
            [[UIActivityViewController alloc] initWithActivityItems:@[fileURL]
                                                applicationActivities:nil];
        // iPad needs a source
        share.popoverPresentationController.sourceView = vc.view;
        share.popoverPresentationController.sourceRect =
            CGRectMake(vc.view.bounds.size.width / 2,
                        vc.view.bounds.size.height / 2, 0, 0);
        [vc presentViewController:share animated:YES completion:nil];
        NSLog(@"[sys][META] share sheet presented for %@", fileURL.path);
    });
}

extern "C" void KovaMetaRip_Scan(void) {
    static bool done = false;
    if (done) return;

    NSLog(@"[sys][META] starting metadata scan");

    // Walk process memory regions, looking inside RW regions for the magic.
    mach_vm_address_t addr = 0;
    uintptr_t foundAt = 0;
    size_t blobLen = 0;
    int regionsScanned = 0;
    const int maxRegions = 500;

    while (regionsScanned < maxRegions) {
        mach_vm_size_t size = 0;
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t object = MACH_PORT_NULL;

        kern_return_t kr = mach_vm_region(mach_task_self(),
                                           &addr, &size,
                                           VM_REGION_BASIC_INFO_64,
                                           (vm_region_info_t)&info,
                                           &infoCount, &object);
        if (kr != KERN_SUCCESS) break;

        // Only RW (or RWX) regions hold decrypted metadata
        if ((info.protection & VM_PROT_READ)  &&
            (info.protection & VM_PROT_WRITE) &&
            size > 0x4000 && size < 0x20000000)
        {
            uintptr_t f = 0;
            size_t len = 0;
            if (KovaMetaRip_ScanRegionForMetadata((uintptr_t)addr, (size_t)size,
                                                   &f, &len))
            {
                foundAt = f;
                blobLen = len;
                NSLog(@"[sys][META] found magic at 0x%lx, blob=%zu bytes",
                      (unsigned long)foundAt, blobLen);
                break;
            }
        }

        addr += size;
        regionsScanned++;
    }

    if (!foundAt || !blobLen) {
        NSLog(@"[sys][META] no decrypted metadata found after %d regions",
              regionsScanned);
        return;
    }

    // Copy the blob — malloc so NSData's freeWhenDone can call free() on it.
    uint8_t *buf = (uint8_t*)malloc(blobLen);
    if (!buf) { NSLog(@"[sys][META] malloc(%zu) failed", blobLen); return; }
    mach_vm_size_t got = 0;
    kern_return_t kr = mach_vm_read_overwrite(mach_task_self(),
                                               (mach_vm_address_t)foundAt,
                                               blobLen,
                                               (mach_vm_address_t)buf,
                                               &got);
    if (kr != KERN_SUCCESS || got != blobLen) {
        NSLog(@"[sys][META] read failed kr=%d got=%llu", kr, got);
        free(buf);
        return;
    }

    // Write to Documents
    NSString *doc = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,
                                                        NSUserDomainMask,
                                                        YES).firstObject;
    NSString *path = [doc stringByAppendingPathComponent:@"decrypted_metadata.dat"];
    NSData *data = [NSData dataWithBytesNoCopy:buf length:blobLen
                                    freeWhenDone:YES];
    NSError *err = nil;
    if (![data writeToFile:path options:NSDataWritingAtomic error:&err]) {
        NSLog(@"[sys][META] write failed: %@", err);
        return;
    }
    NSLog(@"[sys][META] saved %zu bytes → %@", blobLen, path);

    done = true;

    // Pop the share sheet so user can route to Files app → Downloads
    NSURL *url = [NSURL fileURLWithPath:path];
    KovaMetaRip_PresentShareSheet(url);
}
