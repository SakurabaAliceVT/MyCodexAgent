cmake_minimum_required(VERSION 4.0.0)
project(cpp_template_verification LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
# 対象ソース、依存、テストを案件仕様に従って追加する。

include(CTest)
if(BUILD_TESTING)
  add_executable(cpp_template_test tests/test.cpp)
  add_test(NAME cpp_template_assertion COMMAND cpp_template_test)
endif()
