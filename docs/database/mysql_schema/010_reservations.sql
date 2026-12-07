CREATE TABLE
    IF NOT EXISTS `warehouse_bin_reservations` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `reservation_type` ENUM ('space', 'stock') NOT NULL,
        `status` ENUM ('active', 'fulfilled', 'cancelled') NOT NULL DEFAULT 'active',
        `warehouse_bin_id` BIGINT UNSIGNED NOT NULL,
        `material_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `transaction_line_id` BIGINT UNSIGNED NOT NULL,
        `expires_at` DATETIME NULL DEFAULT NULL,
        `released_at` DATETIME NULL DEFAULT NULL,
        `created_by` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_warehouse_bin_reservations_id_type_bin` (`id`, `reservation_type`, `warehouse_bin_id`),
        KEY `idx_warehouse_bin_reservations_bin_type_status` (`warehouse_bin_id`, `reservation_type`, `status`),
        KEY `idx_warehouse_bin_reservations_material_id` (`material_id`),
        KEY `idx_warehouse_bin_reservations_batch_id_material_id` (`batch_id`, `material_id`),
        KEY `idx_warehouse_bin_reservations_unit_of_measurement_id` (`unit_of_measurement_id`),
        KEY `idx_warehouse_bin_reservations_transaction_line_id` (`transaction_line_id`),
        KEY `idx_warehouse_bin_reservations_status_expires_at` (`status`, `expires_at`),
        KEY `idx_warehouse_bin_reservations_created_by` (`created_by`),
        CONSTRAINT `fk_warehouse_bin_reservations_warehouse_bin_id` FOREIGN KEY (`warehouse_bin_id`) REFERENCES `warehouse_bins` (`id`),
        CONSTRAINT `fk_warehouse_bin_reservations_material_id` FOREIGN KEY (`material_id`) REFERENCES `materials` (`id`),
        CONSTRAINT `fk_warehouse_bin_reservations_batch` FOREIGN KEY (`batch_id`, `material_id`) REFERENCES `batches` (`id`, `material_id`),
        CONSTRAINT `fk_warehouse_bin_reservations_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `fk_warehouse_bin_reservations_transaction_line_id` FOREIGN KEY (`transaction_line_id`) REFERENCES `transaction_lines` (`id`),
        CONSTRAINT `fk_warehouse_bin_reservations_created_by` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`),
        CONSTRAINT `chk_warehouse_bin_reservations_amount` CHECK (`amount` > 0),
        CONSTRAINT `chk_warehouse_bin_reservations_stock_has_batch` CHECK (
            `reservation_type` = 'space'
            OR `batch_id` IS NOT NULL
        ),
        CONSTRAINT `chk_warehouse_bin_reservations_released_at` CHECK (
            (`status` = 'active') = (`released_at` IS NULL)
        )
    );
