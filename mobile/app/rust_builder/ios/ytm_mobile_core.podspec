# El motor de ytm-rs, compilado con cargo antes de `flutter build ios` (ver
# .github/workflows/mobile-ios.yml), que deja aquí libytm_mobile_core.a. Se enlaza entero
# (-force_load) dentro de ytm_mobile_core.framework, de donde la app lo abre con
# dart:ffi. Es lo que hace cargokit, sin compilar Rust desde Xcode.
Pod::Spec.new do |s|
  s.name             = 'ytm_mobile_core'
  s.version          = '0.1.0'
  s.summary          = 'El motor de ytm-rs.'
  s.homepage         = 'https://github.com/grapedjuice/ytm-rs'
  s.license          = { :type => 'GPL-3.0-only' }
  s.author           = 'ytm-rs'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  # Lo que piden reqwest (native-tls) y la biblioteca estándar de Rust en iOS, y
  # Foundation para Classes/backup.m.
  s.frameworks       = 'Security', 'CoreFoundation', 'SystemConfiguration', 'Foundation'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'OTHER_LDFLAGS' => '-force_load "${PODS_TARGET_SRCROOT}/libytm_mobile_core.a"',
  }
end
