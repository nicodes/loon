cmake_minimum_required(VERSION 3.22)

find_program(LOON_GOOSE_EXECUTABLE NAMES goose REQUIRED)
find_package(Threads REQUIRED)

if(CMAKE_SYSTEM_NAME STREQUAL "Windows")
    set(LOON_BACKEND windows)
    set(LOON_DEFAULT_COLOR TrueColor)
elseif(CMAKE_SYSTEM_NAME MATCHES "^(Linux|Darwin)$")
    set(LOON_BACKEND posix)
    set(LOON_DEFAULT_COLOR Ansi16)
else()
    message(FATAL_ERROR "Loon has no terminal backend for ${CMAKE_SYSTEM_NAME}")
endif()

set(backend "${CMAKE_CURRENT_BINARY_DIR}/backend.goose")
set(output "${CMAKE_CURRENT_BINARY_DIR}/loon_terminal_backend.c")
configure_file(src/terminal/backend.goose.in "${backend}" @ONLY)
file(GLOB_RECURSE modules CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/*.goose"
    "${CMAKE_CURRENT_SOURCE_DIR}/terminal/*.goose")
list(APPEND modules "${CMAKE_CURRENT_SOURCE_DIR}/src/terminal/interrupt.c")

add_custom_command(OUTPUT "${output}"
    COMMAND "${LOON_GOOSE_EXECUTABLE}" --offline --standalone
        --header "${CMAKE_CURRENT_BINARY_DIR}/loon_terminal_backend.h" "${backend}" -o "${output}"
    DEPENDS "${backend}" "${LOON_GOOSE_EXECUTABLE}" loon.goose loon.build ${modules}
    VERBATIM)

add_library(loon_terminal_backend STATIC "${output}" "${CMAKE_CURRENT_SOURCE_DIR}/src/terminal/interrupt.c")
target_compile_definitions(loon_terminal_backend PRIVATE goose_init=loon_backend_init goose_exit=loon_backend_exit)
target_link_libraries(loon_terminal_backend PUBLIC Threads::Threads)
if(NOT WIN32)
    target_link_libraries(loon_terminal_backend PUBLIC m ${CMAKE_DL_LIBS})
endif()
