CREATE TABLE
    IF NOT EXISTS `weighings` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `box_number` VARCHAR(63) NOT NULL,
        `scale_serial_code` VARCHAR(127) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `written_gross_weight` DECIMAL(20, 4) NOT NULL,
        `actual_gross_weight` DECIMAL(20, 4) NOT NULL,
        `packaging_weight` DECIMAL(20, 4) NOT NULL,
        `estimated_net_weight` DECIMAL(20, 4) GENERATED ALWAYS AS (`actual_gross_weight` - `packaging_weight`) STORED,
        `moisture_content` DECIMAL(5, 2) NULL DEFAULT NULL,
        `local_date` DATE NOT NULL,
        `created_by` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_weighings_batch_id_box_number` (`batch_id`, `box_number`),
        KEY `idx_weighings_warehouse_facility_id_local_date` (`warehouse_facility_id`, `local_date`),
        KEY `idx_weighings_unit_of_measurement_id` (`unit_of_measurement_id`),
        KEY `idx_weighings_created_by` (`created_by`),
        CONSTRAINT `fk_weighings_warehouse_facility_id` FOREIGN KEY (`warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`),
        CONSTRAINT `fk_weighings_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_weighings_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `fk_weighings_created_by` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`),
        CONSTRAINT `chk_weighings_weights` CHECK (
            `written_gross_weight` > 0
            AND `actual_gross_weight` > 0
            AND `packaging_weight` >= 0
            AND `packaging_weight` <= `actual_gross_weight`
        ),
        CONSTRAINT `chk_weighings_moisture_content` CHECK (`moisture_content` BETWEEN 0 AND 100)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_processes` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL,
        `production_group_id` BIGINT UNSIGNED NOT NULL,
        `receiver_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_pg_processes_id_transaction_type` (`id`, `transaction_type`),
        KEY `idx_pg_processes_production_group_id` (`production_group_id`),
        KEY `idx_pg_processes_receiver_id` (`receiver_id`),
        CONSTRAINT `fk_pg_processes_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_pg_processes_production_group_id` FOREIGN KEY (`production_group_id`) REFERENCES `production_groups` (`id`),
        CONSTRAINT `fk_pg_processes_receiver_id` FOREIGN KEY (`receiver_id`) REFERENCES `employees` (`id`),
        CONSTRAINT `chk_pg_processes_transaction_type` CHECK (
            `transaction_type` IN (
                'production_group_order',
                'production_group_end_of_day_return',
                'production_group_reject',
                'production_group_waste'
            )
        )
    );

CREATE TABLE
    IF NOT EXISTS `production_group_process_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_group_process_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_pg_process_details_id_process_id` (`id`, `production_group_process_id`),
        KEY `idx_pg_process_details_process_id` (`production_group_process_id`),
        KEY `idx_pg_process_details_batch_id` (`batch_id`),
        KEY `idx_pg_process_details_unit_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_pg_process_details_transaction_line` FOREIGN KEY (`id`, `production_group_process_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_pg_process_details_process_id` FOREIGN KEY (`production_group_process_id`) REFERENCES `production_group_processes` (`id`),
        CONSTRAINT `fk_pg_process_details_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_pg_process_details_unit_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_pg_process_details_amount` CHECK (`amount` > 0)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_orders` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_group_order',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_pg_orders_process` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `production_group_processes` (`id`, `transaction_type`),
        CONSTRAINT `chk_pg_orders_transaction_type` CHECK (`transaction_type` = 'production_group_order')
    );

CREATE TABLE
    IF NOT EXISTS `production_group_order_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_group_order_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_pg_order_details_header_id` (`production_group_order_id`),
        CONSTRAINT `fk_pg_order_details_process_detail` FOREIGN KEY (`id`, `production_group_order_id`) REFERENCES `production_group_process_details` (`id`, `production_group_process_id`),
        CONSTRAINT `fk_pg_order_details_header_id` FOREIGN KEY (`production_group_order_id`) REFERENCES `production_group_orders` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_end_of_day_returns` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_group_end_of_day_return',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_pg_eod_returns_process` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `production_group_processes` (`id`, `transaction_type`),
        CONSTRAINT `chk_pg_eod_returns_transaction_type` CHECK (`transaction_type` = 'production_group_end_of_day_return')
    );

CREATE TABLE
    IF NOT EXISTS `production_group_end_of_day_return_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_group_end_of_day_return_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_pg_eod_return_details_header_id` (`production_group_end_of_day_return_id`),
        CONSTRAINT `fk_pg_eod_return_details_process_detail` FOREIGN KEY (`id`, `production_group_end_of_day_return_id`) REFERENCES `production_group_process_details` (`id`, `production_group_process_id`),
        CONSTRAINT `fk_pg_eod_return_details_header_id` FOREIGN KEY (`production_group_end_of_day_return_id`) REFERENCES `production_group_end_of_day_returns` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_rejects` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_group_reject',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_pg_rejects_process` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `production_group_processes` (`id`, `transaction_type`),
        CONSTRAINT `chk_pg_rejects_transaction_type` CHECK (`transaction_type` = 'production_group_reject')
    );

CREATE TABLE
    IF NOT EXISTS `production_group_reject_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_group_reject_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_pg_reject_details_header_id` (`production_group_reject_id`),
        CONSTRAINT `fk_pg_reject_details_process_detail` FOREIGN KEY (`id`, `production_group_reject_id`) REFERENCES `production_group_process_details` (`id`, `production_group_process_id`),
        CONSTRAINT `fk_pg_reject_details_header_id` FOREIGN KEY (`production_group_reject_id`) REFERENCES `production_group_rejects` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_wastes` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_group_waste',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_pg_wastes_process` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `production_group_processes` (`id`, `transaction_type`),
        CONSTRAINT `chk_pg_wastes_transaction_type` CHECK (`transaction_type` = 'production_group_waste')
    );

CREATE TABLE
    IF NOT EXISTS `production_group_waste_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_group_waste_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_pg_waste_details_header_id` (`production_group_waste_id`),
        CONSTRAINT `fk_pg_waste_details_process_detail` FOREIGN KEY (`id`, `production_group_waste_id`) REFERENCES `production_group_process_details` (`id`, `production_group_process_id`),
        CONSTRAINT `fk_pg_waste_details_header_id` FOREIGN KEY (`production_group_waste_id`) REFERENCES `production_group_wastes` (`id`)
    );

