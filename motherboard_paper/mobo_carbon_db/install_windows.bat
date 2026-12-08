@echo off
REM Builds the mobo_carbon database on this PC. Needs MySQL 8.0.16+ or MariaDB 10.5+.
REM If "mysql" is not found, add e.g. C:\Program Files\MySQL\MySQL Server 8.0\bin to PATH.
cd /d "%~dp0"
echo Enter your MySQL root password when asked (once per file).
for %%f in (01_schema.sql 02_seed_data.sql 03_calculations.sql 04_comparison_views.sql 06_psu_usage_carbon_cost.sql 08_component_power_model.sql 09_tests.sql 10_store_run.sql) do (
  echo Running %%f ...
  mysql -u root -p < %%f || (echo FAILED on %%f & pause & exit /b 1)
)
echo Running example calculations ...
mysql -u root -p --table < 05_run_comparison.sql > results_comparison.txt
mysql -u root -p --table < 07_run_cost.sql > results_cost.txt
mysql -u root -p --table < 09_tests.sql > results_tests.txt
echo Done. See results_comparison.txt and results_cost.txt
pause
