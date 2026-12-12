cmake_minimum_required(VERSION 4.0.0)
project(@projectName@ LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
# 対象ソース、依存、テストを案件仕様に従って追加する。
