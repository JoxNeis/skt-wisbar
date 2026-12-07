CREATE TABLE
    IF NOT EXISTS `handovers` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL,
        `location_id` BIGINT UNSIGNED NOT NULL,
        `receiver_warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `sender_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `receiver_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_handovers_id_transaction_type` (`id`, `transaction_type`),
        KEY `idx_handovers_location_id` (`location_id`),
        KEY `idx_handovers_receiver_warehouse_facility_id` (`receiver_warehouse_facility_id`),
        KEY `idx_handovers_sender_id` (`sender_id`),
        KEY `idx_handovers_receiver_id` (`receiver_id`),
        CONSTRAINT `fk_handovers_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_handovers_location_id` FOREIGN KEY (`location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `fk_handovers_receiver_warehouse_facility_id` FOREIGN KEY (`receiver_warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`),
        CONSTRAINT `fk_handovers_sender_id` FOREIGN KEY (`sender_id`) REFERENCES `employees` (`id`),
        CONSTRAINT `fk_handovers_receiver_id` FOREIGN KEY (`receiver_id`) REFERENCES `employees` (`id`),
        CONSTRAINT `chk_handovers_sender_not_receiver` CHECK (`sender_id` IS NULL OR `sender_id` <> `receiver_id`)
    );

CREATE TABLE
    IF NOT EXISTS `handover_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `handover_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_handover_details_id_handover_id` (`id`, `handover_id`),
        KEY `idx_handover_details_handover_id` (`handover_id`),
        KEY `idx_handover_details_batch_id` (`batch_id`),
        KEY `idx_handover_details_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_handover_details_transaction_line` FOREIGN KEY (`id`, `handover_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_handover_details_handover_id` FOREIGN KEY (`handover_id`) REFERENCES `handovers` (`id`),
        CONSTRAINT `fk_handover_details_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_handover_details_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_handover_details_amount` CHECK (`amount` > 0)
    );
