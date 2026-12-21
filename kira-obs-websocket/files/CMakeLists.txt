cmake_minimum_required(VERSION 3.28)
project(kira-obs-websocket LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_INCLUDE_CURRENT_DIR ON)

find_package(libobs REQUIRED)
find_package(obs-frontend-api REQUIRED)
set_target_properties(OBS::libobs OBS::obs-frontend-api PROPERTIES IMPORTED_GLOBAL TRUE)
add_library(OBS::frontend-api ALIAS OBS::obs-frontend-api)

set(vendor "${CMAKE_CURRENT_SOURCE_DIR}/../vendor")

add_library(qrcodegencpp STATIC "${vendor}/qrcodegen/cpp/qrcodegen.cpp")
target_include_directories(qrcodegencpp PUBLIC "${vendor}/qrcodegen/cpp")
add_library(qrcodegencpp::qrcodegencpp ALIAS qrcodegencpp)

add_library(Websocketpp::Websocketpp INTERFACE IMPORTED GLOBAL)
target_include_directories(Websocketpp::Websocketpp SYSTEM INTERFACE "${vendor}/websocketpp")

add_library(Asio::Asio INTERFACE IMPORTED GLOBAL)
target_include_directories(Asio::Asio SYSTEM INTERFACE "${vendor}/asio/asio/include")

# the plugin's find_package calls expect obs-studio's own finders; the targets above already exist
foreach(pkg Websocketpp Asio qrcodegencpp)
  file(WRITE "${CMAKE_BINARY_DIR}/finders/Find${pkg}.cmake" "set(${pkg}_FOUND TRUE)\n")
endforeach()
list(APPEND CMAKE_MODULE_PATH "${CMAKE_BINARY_DIR}/finders")

function(target_export)
endfunction()

function(set_target_properties_obs target)
  set_target_properties(${target} PROPERTIES PREFIX "" AUTOMOC ON AUTOUIC ON AUTORCC ON)
  install(TARGETS ${target} LIBRARY DESTINATION lib/obs-modules/plugins)
  install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/data/" DESTINATION share/obs/obs-modules/plugins/${target})
endfunction()

add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/.." obs-websocket)
