cmake_minimum_required(VERSION 4.0.0)
project(c_template_verification LANGUAGES C)

set(CMAKE_C_STANDARD 17)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)
# 対象ソース、依存、テストを案件仕様に従って追加する。

include(CTest)
if(BUILD_TESTING)
  add_executable(c_template_test tests/test.c)
  add_test(NAME c_template_assertion COMMAND c_template_test)
endif()
