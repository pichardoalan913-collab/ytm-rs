// Marca una carpeta para que no vaya al respaldo de iCloud. La llama el motor de Rust
// (mobile/core/src/engine.rs) con la carpeta de las descargas, que puede ocupar gigas.
#import <Foundation/Foundation.h>

int ytm_exclude_from_backup(const char *path) {
  @autoreleasepool {
    NSString *p = [NSString stringWithUTF8String:path];
    if (p == nil) {
      return 0;
    }
    NSURL *url = [NSURL fileURLWithPath:p isDirectory:YES];
    NSError *error = nil;
    return [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&error] ? 1 : 0;
  }
}
