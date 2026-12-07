# Touchpad pinch rotations from Wayland compositors, which SDL doesn't
# report, layer-shell surfaces for panels and docks, a lock screen's
# surfaces, popups as surfaces of their own, the KDE appmenu protocol,
# which ties windows to their menus, and the Cacao desktop's own, which
# opens a window under a status item. Linux only.

find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)

add_library(CacaoWayland
  appmenu.c
  gestures.c
  layer_shell.c
  popup.c
  session_lock.c
  status_item.c)

target_include_directories(CacaoWayland
  PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
  PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(CacaoWayland PRIVATE
  PkgConfig::WAYLAND_CLIENT)

install(TARGETS CacaoWayland
  ARCHIVE DESTINATION ${CACAO_INSTALL_LIBDIR}
  LIBRARY DESTINATION ${CACAO_INSTALL_LIBDIR}
  RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

# The C module, for the Swift modules that import it.
install(FILES
    include/CacaoWayland.h
    include/module.modulemap
  DESTINATION ${CACAO_INSTALL_CMODULEDIR}/CacaoWayland)
