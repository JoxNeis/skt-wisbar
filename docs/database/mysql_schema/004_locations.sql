CREATE TABLE
    IF NOT EXISTS `locations` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `location_type` ENUM ('vendor', 'plant') NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `address` TEXT NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_locations_id_location_type` (`id`, `location_type`),
        UNIQUE KEY `uq_locations_code` (`code`, (NULLIF(`is_deleted`, 1)))
    );

CREATE TABLE
    IF NOT EXISTS `vendor_locations` (
        `id` BIGINT UNSIGNED NOT NULL,
        `location_type` ENUM ('vendor', 'plant') NOT NULL DEFAULT 'vendor',
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_vendor_locations_location` FOREIGN KEY (`id`, `location_type`) REFERENCES `locations` (`id`, `location_type`),
        CONSTRAINT `chk_vendor_locations_location_type` CHECK (`location_type` = 'vendor')
    );

CREATE TABLE
    IF NOT EXISTS `plant_locations` (
        `id` BIGINT UNSIGNED NOT NULL,
        `location_type` ENUM ('vendor', 'plant') NOT NULL DEFAULT 'plant',
        `plant_type` ENUM ('skt_inhouse', 'third_party') NOT NULL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_plant_locations_location` FOREIGN KEY (`id`, `location_type`) REFERENCES `locations` (`id`, `location_type`),
        CONSTRAINT `chk_plant_locations_location_type` CHECK (`location_type` = 'plant')
    );

CREATE TABLE
    IF NOT EXISTS `plant_site_areas` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `plant_location_id` BIGINT UNSIGNED NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_plant_site_areas_id_plant_location_id` (`id`, `plant_location_id`),
        UNIQUE KEY `uq_plant_site_areas_plant_location_id_code` (
            `plant_location_id`,
            `code`,
            (NULLIF(`is_deleted`, 1))
        ),
        CONSTRAINT `fk_plant_site_areas_plant_location_id` FOREIGN KEY (`plant_location_id`) REFERENCES `plant_locations` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `plant_sub_brands` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `plant_location_id` BIGINT UNSIGNED NOT NULL,
        `sub_brand_id` BIGINT UNSIGNED NOT NULL,
        `valid_from` DATE NOT NULL,
        `valid_until` DATE NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_plant_sub_brands_plant_sub_brand_valid_from` (
            `plant_location_id`,
            `sub_brand_id`,
            `valid_from`,
            (NULLIF(`is_deleted`, 1))
        ),
        KEY `idx_plant_sub_brands_sub_brand_id` (`sub_brand_id`),
        CONSTRAINT `fk_plant_sub_brands_plant_location_id` FOREIGN KEY (`plant_location_id`) REFERENCES `plant_locations` (`id`),
        CONSTRAINT `fk_plant_sub_brands_sub_brand_id` FOREIGN KEY (`sub_brand_id`) REFERENCES `sub_brands` (`id`),
        CONSTRAINT `chk_plant_sub_brands_valid_from_before_valid_until` CHECK (
            `valid_until` IS NULL
            OR `valid_from` <= `valid_until`
        )
    );