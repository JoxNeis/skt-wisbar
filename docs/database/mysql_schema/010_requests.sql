CREATE TABLE
    IF NOT EXISTS `requests` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'request',
        `location_id` BIGINT UNSIGNED NOT NULL,
        `warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_requests_id_transaction_type` (`id`, `transaction_type`),
        KEY `idx_requests_location_id` (`location_id`),
        KEY `idx_requests_warehouse_facility_id` (`warehouse_facility_id`),
        CONSTRAINT `fk_requests_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_requests_location_id` FOREIGN KEY (`location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `fk_requests_warehouse_facility_id` FOREIGN KEY (`warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `request_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `request_id` BIGINT UNSIGNED NOT NULL,
        `material_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NULL DEFAULT NULL, -- NULL = any batch of the material
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_request_details_id_request_id` (`id`, `request_id`),
        KEY `idx_request_details_request_id` (`request_id`),
        KEY `idx_request_details_material_id` (`material_id`),
        KEY `idx_request_details_batch_id_material_id` (`batch_id`, `material_id`),
        KEY `idx_request_details_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_request_details_transaction_line` FOREIGN KEY (`id`, `request_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_request_details_request_id` FOREIGN KEY (`request_id`) REFERENCES `requests` (`id`),
        CONSTRAINT `fk_request_details_material_id` FOREIGN KEY (`material_id`) REFERENCES `materials` (`id`),
        CONSTRAINT `fk_request_details_batch` FOREIGN KEY (`batch_id`, `material_id`) REFERENCES `batches` (`id`, `material_id`),
        CONSTRAINT `fk_request_details_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_request_details_amount` CHECK (`amount` > 0)
    );
