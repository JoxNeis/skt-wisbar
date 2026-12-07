CREATE TABLE
    IF NOT EXISTS `production_groups` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `production_facility_id` BIGINT UNSIGNED NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_production_groups_production_facility_id_code` (
            `production_facility_id`,
            `code`,
            (NULLIF(`is_deleted`, 1))
        ),
        CONSTRAINT `fk_production_groups_production_facility_id` FOREIGN KEY (`production_facility_id`) REFERENCES `production_facilities` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_group_sub_brands` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `production_group_id` BIGINT UNSIGNED NOT NULL,
        `sub_brand_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_production_group_sub_brands_group_sub_brand` (
            `production_group_id`,
            `sub_brand_id`,
            (NULLIF(`is_deleted`, 1))
        ),
        KEY `idx_production_group_sub_brands_sub_brand_id` (`sub_brand_id`),
        CONSTRAINT `fk_production_group_sub_brands_production_group_id` FOREIGN KEY (`production_group_id`) REFERENCES `production_groups` (`id`),
        CONSTRAINT `fk_production_group_sub_brands_sub_brand_id` FOREIGN KEY (`sub_brand_id`) REFERENCES `sub_brands` (`id`)
    );