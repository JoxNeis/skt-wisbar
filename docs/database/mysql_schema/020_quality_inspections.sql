CREATE TABLE
    IF NOT EXISTS `quality_inspections` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'quality_inspection',
        `warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `inspector_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_quality_inspections_warehouse_facility_id` (`warehouse_facility_id`),
        KEY `idx_quality_inspections_inspector_id` (`inspector_id`),
        CONSTRAINT `fk_quality_inspections_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_quality_inspections_warehouse_facility_id` FOREIGN KEY (`warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`),
        CONSTRAINT `fk_quality_inspections_inspector_id` FOREIGN KEY (`inspector_id`) REFERENCES `employees` (`id`),
        CONSTRAINT `chk_quality_inspections_transaction_type` CHECK (`transaction_type` = 'quality_inspection')
    );

CREATE TABLE
    IF NOT EXISTS `quality_inspection_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `quality_inspection_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `result` ENUM ('released', 'on_hold', 'blocked') NOT NULL,
        `findings` TEXT NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_quality_inspection_details_inspection_batch` (`quality_inspection_id`, `batch_id`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_quality_inspection_details_batch_id` (`batch_id`),
        CONSTRAINT `fk_quality_inspection_details_transaction_line` FOREIGN KEY (`id`, `quality_inspection_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_quality_inspection_details_quality_inspection_id` FOREIGN KEY (`quality_inspection_id`) REFERENCES `quality_inspections` (`id`),
        CONSTRAINT `fk_quality_inspection_details_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`)
    );
