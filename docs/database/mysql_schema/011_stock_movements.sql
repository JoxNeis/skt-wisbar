CREATE TABLE
    IF NOT EXISTS `stock_movements` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'stock_movement',
        `location_id` BIGINT UNSIGNED NOT NULL,
        `warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_stock_movements_id_transaction_type` (`id`, `transaction_type`),
        KEY `idx_stock_movements_location_id` (`location_id`),
        KEY `idx_stock_movements_warehouse_facility_id` (`warehouse_facility_id`),
        CONSTRAINT `fk_stock_movements_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_stock_movements_location_id` FOREIGN KEY (`location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `fk_stock_movements_warehouse_facility_id` FOREIGN KEY (`warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `stock_movement_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `stock_movement_id` BIGINT UNSIGNED NOT NULL,
        `warehouse_bin_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `warehouse_bin_reservation_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `reservation_type` ENUM ('space', 'stock') GENERATED ALWAYS AS (IF(`movement_type` = 'in', 'space', 'stock')) STORED,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_stock_movement_details_id_stock_movement_id_movement_type` (`id`, `stock_movement_id`, `movement_type`),
        KEY `idx_stock_movement_details_warehouse_bin_reservation` (`warehouse_bin_reservation_id`, `reservation_type`, `warehouse_bin_id`),
        KEY `idx_stock_movement_details_stock_movement_id` (`stock_movement_id`),
        KEY `idx_stock_movement_details_warehouse_bin_id` (`warehouse_bin_id`),
        KEY `idx_stock_movement_details_batch_id` (`batch_id`),
        KEY `idx_stock_movement_details_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_stock_movement_details_transaction_line` FOREIGN KEY (`id`, `stock_movement_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_stock_movement_details_stock_movement_id` FOREIGN KEY (`stock_movement_id`) REFERENCES `stock_movements` (`id`),
        CONSTRAINT `fk_stock_movement_details_warehouse_bin_id` FOREIGN KEY (`warehouse_bin_id`) REFERENCES `warehouse_bins` (`id`),
        CONSTRAINT `fk_stock_movement_details_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_stock_movement_details_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `fk_stock_movement_details_warehouse_bin_reservation` FOREIGN KEY (`warehouse_bin_reservation_id`, `reservation_type`, `warehouse_bin_id`) REFERENCES `warehouse_bin_reservations` (`id`, `reservation_type`, `warehouse_bin_id`),
        CONSTRAINT `chk_stock_movement_details_amount` CHECK (`amount` > 0)
    );
