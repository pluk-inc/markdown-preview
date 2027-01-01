cmake_minimum_required(VERSION 3.21)
project(markdown-preview VERSION 0.1.2 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Svg Xml Test)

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

file(GLOB markdown-preview_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM markdown-preview_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(markdown-preview_core STATIC ${markdown-preview_sources})
target_include_directories(markdown-preview_core PUBLIC src)
target_link_libraries(markdown-preview_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Svg Qt6::Xml mdcore)
target_compile_options(markdown-preview_core PUBLIC -Wall -Wextra)
target_compile_definitions(markdown-preview_core PUBLIC APP_VERSION="${PROJECT_VERSION}")

set(POSTHOG_PROJECT_TOKEN "$ENV{POSTHOG_PROJECT_TOKEN}" CACHE STRING "PostHog project token of a release build")
if(NOT POSTHOG_PROJECT_TOKEN AND EXISTS ${CMAKE_SOURCE_DIR}/posthog-token)
  file(STRINGS ${CMAKE_SOURCE_DIR}/posthog-token POSTHOG_PROJECT_TOKEN LIMIT_COUNT 1)
endif()
if(POSTHOG_PROJECT_TOKEN AND NOT POSTHOG_PROJECT_TOKEN MATCHES "^phc_[A-Za-z0-9_]+$")
  message(FATAL_ERROR "POSTHOG_PROJECT_TOKEN is not a PostHog project token (phc_...)")
endif()
set(PACKAGE_KIND system CACHE STRING "The package of this build: archive, snap, or system")
target_compile_definitions(markdown-preview_core PRIVATE PACKAGE_KIND="${PACKAGE_KIND}")
set_source_files_properties(src/usagereport.cpp PROPERTIES COMPILE_DEFINITIONS
  "POSTHOG_PROJECT_TOKEN=\"${POSTHOG_PROJECT_TOKEN}\"")

add_executable(markdown-preview src/main.cpp src/resources.qrc)
target_link_libraries(markdown-preview PRIVATE markdown-preview_core)

option(BUILD_TESTING "Build the tests" ON)
if(BUILD_TESTING)
  enable_testing()
  add_executable(markdown-preview_tests tests/markdown-preview_tests.cpp src/resources.qrc)
  target_link_libraries(markdown-preview_tests PRIVATE markdown-preview_core Qt6::Test)
  foreach(group RANGE 1 8)
    add_test(NAME markdown-preview_tests_${group} COMMAND markdown-preview_tests)
    set_tests_properties(markdown-preview_tests_${group} PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;MDP_TEST_GROUP=${group}/8")
  endforeach()
endif()

include(GNUInstallDirs)
install(TARGETS markdown-preview RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/markdown-preview.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/markdown-preview.png DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/256x256/apps)
install(FILES licenses/lucide.txt DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview)
install(FILES ../LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview)
install(FILES ${core_folder}/extensions/syntax/LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview RENAME syntax.txt)
install(FILES ${core_folder}/pkg/diagram/LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview RENAME diagram.txt)
install(FILES ${core_folder}/pkg/md4c/LICENSE.md DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview RENAME md4c.md)
install(DIRECTORY ${core_folder}/pkg/ratex/licenses/ DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/markdown-preview)
