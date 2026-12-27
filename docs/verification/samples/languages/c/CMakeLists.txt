cmake_minimum_required(VERSION 4.0.0)
project(c_template_verification LANGUAGES C)

set(CMAKE_C_STANDARD 17)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)
add_library(${PROJECT_NAME}_warnings INTERFACE)
set(_msvc_warnings "$<OR:$<C_COMPILER_ID:MSVC>,$<STREQUAL:${CMAKE_C_COMPILER_FRONTEND_VARIANT},MSVC>>")
set(_gnu_warnings "$<AND:$<C_COMPILER_ID:GNU,Clang,AppleClang>,$<NOT:${_msvc_warnings}>>")
target_compile_options(${PROJECT_NAME}_warnings INTERFACE "$<${_msvc_warnings}:/W4>")
target_compile_options(${PROJECT_NAME}_warnings INTERFACE "$<${_gnu_warnings}:-Wall;-Wextra;-Wpedantic>")
# 自作ターゲット作成後に target_link_libraries(対象 PRIVATE ${PROJECT_NAME}_warnings) を追加する。
# 対象ソース、依存、テストを案件仕様に従って追加する。

include(CTest)
if(BUILD_TESTING)
  add_executable(c_template_test tests/test.c)
  target_link_libraries(c_template_test PRIVATE ${PROJECT_NAME}_warnings)
  add_test(NAME c_template_assertion COMMAND c_template_test)
endif()
