# El motor de ytm-rs, compilado con cargo antes de `flutter build windows` (ver
# .github/workflows/mobile-windows.yml), que deja aquí ytm_mobile_core.dll. Flutter lo
# copia junto al .exe.
cmake_minimum_required(VERSION 3.14)
project(ytm_mobile_core LANGUAGES CXX)

set(ytm_mobile_core_bundled_libraries
  "${CMAKE_CURRENT_SOURCE_DIR}/ytm_mobile_core.dll"
  PARENT_SCOPE
)
