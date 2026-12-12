cmake_minimum_required(VERSION 4.0.0)
project(@projectName@ LANGUAGES C)

set(CMAKE_C_STANDARD 17)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)
# 対象ソース、依存、テストを案件仕様に従って追加する。
