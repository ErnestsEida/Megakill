@echo off
cd /d "%~dp0"
set G=tools\godot\Godot_v4.7.2-stable_win64_console.exe
set R=--map=res://scripts/tests/test_range_map.gd --no-rounds
call :one core %R%
call :one weapons %R%
call :one maps --map=res://scripts/tests/empty_map.gd --no-rounds
call :one elites %R%
call :one enemies_old %R%
call :one enemies_new1 %R%
call :one enemies_new2 %R%
call :one arms %R%
call :one weapons3 %R%
call :one feel %R%
call :one bosses %R%
call :one maps3 --map=res://scripts/tests/empty_map.gd --no-rounds
call :one stress --map=res://scripts/maps/foundry.gd
call :one lobby %R%
call :one avatar %R%
call :one run
call :one meta
call :one menus
call :one audio
call :one audio03
pause
goto :eof
:one
echo == suite %1
%G% --headless --path . res://scenes/main.tscn -- --autotest --suite=%*
goto :eof
