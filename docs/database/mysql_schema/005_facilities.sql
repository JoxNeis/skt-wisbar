CREATE TABLE
    IF NOT EXISTS `facilities` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `facility_type` ENUM ('warehouse', 'production') NOT NULL,
        `plant_location_id` BIGINT UNSIGNED NOT NULL,
        `plant_site_area_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_facilities_id_facility_type` (`id`, `facility_type`),
        UNIQUE KEY `uq_facilities_plant_location_id_code` (
            `plant_location_id`,
            `code`,
            (NULLIF(`is_deleted`, 1))
        ),
        KEY `idx_facilities_plant_site_area_id_plant_location_id` (`plant_site_area_id`, `plant_location_id`),
        CONSTRAINT `fk_facilities_plant_location_id` FOREIGN KEY (`plant_location_id`) REFERENCES `plant_locations` (`id`),
        CONSTRAINT `fk_facilities_plant_site_area` FOREIGN KEY (`plant_site_area_id`, `plant_location_id`) REFERENCES `plant_site_areas` (`id`, `plant_location_id`)
    );

CREATE TABLE
    IF NOT EXISTS `warehouse_facilities` (
        `id` BIGINT UNSIGNED NOT NULL,
        `facility_type` ENUM ('warehouse', 'production') NOT NULL DEFAULT 'warehouse',
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_warehouse_facilities_facility` FOREIGN KEY (`id`, `facility_type`) REFERENCES `facilities` (`id`, `facility_type`),
        CONSTRAINT `chk_warehouse_facilities_facility_type` CHECK (`facility_type` = 'warehouse')
    );

CREATE TABLE
    IF NOT EXISTS `production_facilities` (
        `id` BIGINT UNSIGNED NOT NULL,
        `facility_type` ENUM ('warehouse', 'production') NOT NULL DEFAULT 'production',
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_production_facilities_facility` FOREIGN KEY (`id`, `facility_type`) REFERENCES `facilities` (`id`, `facility_type`),
        CONSTRAINT `chk_production_facilities_facility_type` CHECK (`facility_type` = 'production')
    );
