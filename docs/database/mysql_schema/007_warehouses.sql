CREATE TABLE
    IF NOT EXISTS `warehouse_bins` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `bin_type` ENUM ('storage', 'staging', 'quarantine') NOT NULL DEFAULT 'storage',
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_warehouse_bins_warehouse_facility_id_code` (`warehouse_facility_id`, `code`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_warehouse_bins_bin_type` (`bin_type`),
        CONSTRAINT `fk_warehouse_bins_warehouse_facility_id` FOREIGN KEY (`warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `warehouse_bin_designations` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `warehouse_bin_id` BIGINT UNSIGNED NOT NULL,
        `material_id` BIGINT UNSIGNED NOT NULL,
        `maximum_amount` DECIMAL(18, 4) NULL DEFAULT NULL, -- NULL = no limit
        `unit_of_measurement_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_warehouse_bin_designations_bin_material` (`warehouse_bin_id`, `material_id`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_warehouse_bin_designations_material_id` (`material_id`),
        KEY `idx_warehouse_bin_designations_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_warehouse_bin_designations_warehouse_bin_id` FOREIGN KEY (`warehouse_bin_id`) REFERENCES `warehouse_bins` (`id`),
        CONSTRAINT `fk_warehouse_bin_designations_material_id` FOREIGN KEY (`material_id`) REFERENCES `materials` (`id`),
        CONSTRAINT `fk_warehouse_bin_designations_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_warehouse_bin_designations_maximum_amount` CHECK (`maximum_amount` > 0),
        CONSTRAINT `chk_warehouse_bin_designations_amount_unit_pair` CHECK ((`maximum_amount` IS NULL) = (`unit_of_measurement_id` IS NULL))
    );

CREATE TABLE
    IF NOT EXISTS `warehouse_bin_inventories` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `warehouse_bin_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `current_amount` DECIMAL(18, 4) NOT NULL DEFAULT 0,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_warehouse_bin_inventories_bin_batch` (`warehouse_bin_id`, `batch_id`),
        KEY `idx_warehouse_bin_inventories_batch_id` (`batch_id`),
        KEY `idx_warehouse_bin_inventories_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_warehouse_bin_inventories_warehouse_bin_id` FOREIGN KEY (`warehouse_bin_id`) REFERENCES `warehouse_bins` (`id`),
        CONSTRAINT `fk_warehouse_bin_inventories_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_warehouse_bin_inventories_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_warehouse_bin_inventories_current_amount` CHECK (`current_amount` >= 0)
    );
