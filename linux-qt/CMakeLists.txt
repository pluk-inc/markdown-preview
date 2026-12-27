cmake_minimum_required(VERSION 3.21)
project(markdown-preview LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# The Markdown core: a C library in Odin. Its own script knows when a build is
# needed, so it runs each time.
find_program(ODIN odin REQUIRED)
set(core_folder ${CMAKE_SOURCE_DIR}/../markdown-core)
set(core_library ${CMAKE_BINARY_DIR}/core/libmdcore.a)
add_custom_target(mdcore_build
  COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_BINARY_DIR}/core
  COMMAND ${core_folder}/build.sh ${CMAKE_BINARY_DIR}/core
  BYPRODUCTS ${core_library}
  COMMENT "Building the Markdown core")
find_package(PkgConfig REQUIRED)
pkg_check_modules(core_needs REQUIRED IMPORTED_TARGET
  harfbuzz freetype2 fontconfig fribidi libthai cairo egl glesv2)
find_library(unibreak unibreak REQUIRED)
add_library(mdcore STATIC IMPORTED)
set_target_properties(mdcore PROPERTIES IMPORTED_LOCATION ${core_library})
target_include_directories(mdcore INTERFACE ${core_folder}/include)
target_link_libraries(mdcore INTERFACE PkgConfig::core_needs ${unibreak} m)
add_dependencies(mdcore mdcore_build)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB markdown-preview_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM markdown-preview_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(markdown-preview_core STATIC ${markdown-preview_sources})
target_include_directories(markdown-preview_core PUBLIC src)
target_link_libraries(markdown-preview_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus mdcore)
target_compile_options(markdown-preview_core PUBLIC -Wall -Wextra)

add_executable(markdown-preview src/main.cpp src/resources.qrc)
target_link_libraries(markdown-preview PRIVATE markdown-preview_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(markdown-preview_tests tests/markdown-preview_tests.cpp src/resources.qrc)
target_link_libraries(markdown-preview_tests PRIVATE markdown-preview_core Qt6::Test)
add_test(NAME markdown-preview_tests COMMAND markdown-preview_tests)
set_tests_properties(markdown-preview_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS markdown-preview RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/markdown-preview.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/markdown-preview.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES licenses/lucide.txt DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview)
install(FILES ../LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview)
