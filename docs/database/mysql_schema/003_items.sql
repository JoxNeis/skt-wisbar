CREATE TABLE
    IF NOT EXISTS `brands` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_brands_code` (`code`, (NULLIF(`is_deleted`, 1)))
    );

CREATE TABLE
    IF NOT EXISTS `sub_brands` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `brand_id` BIGINT UNSIGNED NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `cigarette_count` SMALLINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_sub_brands_code` (`code`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_sub_brands_brand_id` (`brand_id`),
        CONSTRAINT `fk_sub_brands_brand_id` FOREIGN KEY (`brand_id`) REFERENCES `brands` (`id`),
        CONSTRAINT `chk_sub_brands_cigarette_count` CHECK (`cigarette_count` > 0)
    );

CREATE TABLE
    IF NOT EXISTS `material_types` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `default_unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `default_days_to_expire` SMALLINT UNSIGNED NULL DEFAULT NULL, -- number of days until a batch expires; NULL = never expires
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_material_types_code` (`code`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_material_types_default_unit_of_measurement_id` (`default_unit_of_measurement_id`),
        CONSTRAINT `fk_material_types_default_unit_of_measurement_id` FOREIGN KEY (`default_unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `materials` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `sub_brand_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `material_type_id` BIGINT UNSIGNED NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `fa_code` VARCHAR(255) NULL DEFAULT NULL,
        `name` VARCHAR(255) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NULL DEFAULT NULL, -- overrides material_types.default_unit_of_measurement_id; NULL = use the default
        `days_to_expire` SMALLINT UNSIGNED NULL DEFAULT NULL, -- overrides material_types.default_days_to_expire; NULL = use the default
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_materials_code` (`code`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_materials_sub_brand_id` (`sub_brand_id`),
        KEY `idx_materials_material_type_id` (`material_type_id`),
        KEY `idx_materials_unit_of_measurement_id` (`unit_of_measurement_id`),
        KEY `idx_materials_fa_code` (`fa_code`),
        CONSTRAINT `fk_materials_sub_brand_id` FOREIGN KEY (`sub_brand_id`) REFERENCES `sub_brands` (`id`),
        CONSTRAINT `fk_materials_material_type_id` FOREIGN KEY (`material_type_id`) REFERENCES `material_types` (`id`),
        CONSTRAINT `fk_materials_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `material_unit_conversions` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `material_id` BIGINT UNSIGNED NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `base_unit_factor` DECIMAL(20, 6) NOT NULL, -- 1 of this unit = base_unit_factor of the material's base unit
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_material_unit_conversions_material_unit` (`material_id`, `unit_of_measurement_id`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_material_unit_conversions_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_material_unit_conversions_material_id` FOREIGN KEY (`material_id`) REFERENCES `materials` (`id`),
        CONSTRAINT `fk_material_unit_conversions_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_material_unit_conversions_base_unit_factor` CHECK (`base_unit_factor` > 0)
    );

CREATE TABLE
    IF NOT EXISTS `batches` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `material_id` BIGINT UNSIGNED NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `production_date` DATE NULL DEFAULT NULL,
        `expiration_date` DATE NULL DEFAULT NULL,
        `valid_from` DATE NULL DEFAULT NULL,
        `valid_until` DATE NULL DEFAULT NULL,
        `quality_status` ENUM ('on_hold', 'released', 'blocked') NOT NULL DEFAULT 'on_hold',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_batches_id_material_id` (`id`, `material_id`),
        UNIQUE KEY `uq_batches_material_id_code` (`material_id`, `code`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_batches_expiration_date` (`expiration_date`),
        KEY `idx_batches_quality_status` (`quality_status`),
        CONSTRAINT `fk_batches_material_id` FOREIGN KEY (`material_id`) REFERENCES `materials` (`id`),
        CONSTRAINT `chk_batches_production_before_expiration` CHECK (
            `production_date` IS NULL
            OR `expiration_date` IS NULL
            OR `production_date` <= `expiration_date`
        ),
        CONSTRAINT `chk_batches_valid_from_before_valid_until` CHECK (
            `valid_from` IS NULL
            OR `valid_until` IS NULL
            OR `valid_from` <= `valid_until`
        )
    );