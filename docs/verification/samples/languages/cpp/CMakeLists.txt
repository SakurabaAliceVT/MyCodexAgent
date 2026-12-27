cmake_minimum_required(VERSION 4.0.0)
project(cpp_template_verification LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
add_library(${PROJECT_NAME}_warnings INTERFACE)
set(_msvc_warnings "$<OR:$<CXX_COMPILER_ID:MSVC>,$<STREQUAL:${CMAKE_CXX_COMPILER_FRONTEND_VARIANT},MSVC>>")
set(_gnu_warnings "$<AND:$<CXX_COMPILER_ID:GNU,Clang,AppleClang>,$<NOT:${_msvc_warnings}>>")
target_compile_options(${PROJECT_NAME}_warnings INTERFACE "$<${_msvc_warnings}:/W4>")
target_compile_options(${PROJECT_NAME}_warnings INTERFACE "$<${_gnu_warnings}:-Wall;-Wextra;-Wpedantic>")
# 自作ターゲット作成後に target_link_libraries(対象 PRIVATE ${PROJECT_NAME}_warnings) を追加する。
# 対象ソース、依存、テストを案件仕様に従って追加する。

include(CTest)
if(BUILD_TESTING)
  add_executable(cpp_template_test tests/test.cpp)
  target_link_libraries(cpp_template_test PRIVATE ${PROJECT_NAME}_warnings)
  add_test(NAME cpp_template_assertion COMMAND cpp_template_test)
endif()
