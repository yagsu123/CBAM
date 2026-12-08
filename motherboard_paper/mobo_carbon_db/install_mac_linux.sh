#!/usr/bin/env bash
# Builds the mobo_carbon database. Needs MySQL 8.0.16+ or MariaDB 10.5+.
set -e
cd "$(dirname "$0")"
read -s -p "MySQL root password: " PW; echo
export MYSQL_PWD="$PW"
for f in 01_schema.sql 02_seed_data.sql 03_calculations.sql 04_comparison_views.sql 06_psu_usage_carbon_cost.sql 08_component_power_model.sql 09_tests.sql 10_store_run.sql; do
  echo "Running $f"; mysql -u root < "$f"
done
mysql -u root --table < 05_run_comparison.sql > results_comparison.txt
mysql -u root --table < 07_run_cost.sql > results_cost.txt
mysql -u root --table < 09_tests.sql > results_tests.txt
echo "Done. See results_comparison.txt and results_cost.txt"
