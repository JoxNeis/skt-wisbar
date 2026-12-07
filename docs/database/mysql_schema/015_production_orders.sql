CREATE TABLE
    IF NOT EXISTS `production_orders` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_order',
        `production_facility_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_orders_production_facility_id` (`production_facility_id`),
        CONSTRAINT `fk_production_orders_request` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `requests` (`id`, `transaction_type`),
        CONSTRAINT `fk_production_orders_production_facility_id` FOREIGN KEY (`production_facility_id`) REFERENCES `production_facilities` (`id`),
        CONSTRAINT `chk_production_orders_transaction_type` CHECK (`transaction_type` = 'production_order')
    );

CREATE TABLE
    IF NOT EXISTS `production_order_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_order_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_details_production_order_id` (`production_order_id`),
        CONSTRAINT `fk_production_order_details_request_detail` FOREIGN KEY (`id`, `production_order_id`) REFERENCES `request_details` (`id`, `request_id`),
        CONSTRAINT `fk_production_order_details_production_order_id` FOREIGN KEY (`production_order_id`) REFERENCES `production_orders` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_order_pickings` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_order_picking',
        `production_order_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_pickings_production_order_id` (`production_order_id`),
        CONSTRAINT `fk_production_order_pickings_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_production_order_pickings_production_order_id` FOREIGN KEY (`production_order_id`) REFERENCES `production_orders` (`id`),
        CONSTRAINT `chk_production_order_pickings_transaction_type` CHECK (`transaction_type` = 'production_order_picking')
    );

CREATE TABLE
    IF NOT EXISTS `production_order_picking_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_order_picking_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'out',
        `production_order_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_picking_details_picking_id` (`production_order_picking_id`),
        KEY `idx_production_order_picking_details_production_order_detail_id` (`production_order_detail_id`),
        CONSTRAINT `fk_production_order_picking_details_stock_movement_detail` FOREIGN KEY (`id`, `production_order_picking_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_production_order_picking_details_picking_id` FOREIGN KEY (`production_order_picking_id`) REFERENCES `production_order_pickings` (`id`),
        CONSTRAINT `fk_production_order_picking_details_production_order_detail_id` FOREIGN KEY (`production_order_detail_id`) REFERENCES `production_order_details` (`id`),
        CONSTRAINT `chk_production_order_picking_details_movement_type` CHECK (`movement_type` = 'out')
    );

CREATE TABLE
    IF NOT EXISTS `production_order_handovers` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_order_handover',
        `production_order_picking_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_handovers_picking_id` (`production_order_picking_id`),
        CONSTRAINT `fk_production_order_handovers_handover` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `handovers` (`id`, `transaction_type`),
        CONSTRAINT `fk_production_order_handovers_picking_id` FOREIGN KEY (`production_order_picking_id`) REFERENCES `production_order_pickings` (`id`),
        CONSTRAINT `chk_production_order_handovers_transaction_type` CHECK (`transaction_type` = 'production_order_handover')
    );

CREATE TABLE
    IF NOT EXISTS `production_order_handover_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_order_handover_id` BIGINT UNSIGNED NOT NULL,
        `production_order_picking_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_handover_details_handover_id` (`production_order_handover_id`),
        KEY `idx_production_order_handover_details_picking_detail_id` (`production_order_picking_detail_id`),
        CONSTRAINT `fk_production_order_handover_details_handover_detail` FOREIGN KEY (`id`, `production_order_handover_id`) REFERENCES `handover_details` (`id`, `handover_id`),
        CONSTRAINT `fk_production_order_handover_details_handover_id` FOREIGN KEY (`production_order_handover_id`) REFERENCES `production_order_handovers` (`id`),
        CONSTRAINT `fk_production_order_handover_details_picking_detail_id` FOREIGN KEY (`production_order_picking_detail_id`) REFERENCES `production_order_picking_details` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `production_order_put_aways` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'production_order_put_away',
        `production_order_handover_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_put_aways_handover_id` (`production_order_handover_id`),
        CONSTRAINT `fk_production_order_put_aways_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_production_order_put_aways_handover_id` FOREIGN KEY (`production_order_handover_id`) REFERENCES `production_order_handovers` (`id`),
        CONSTRAINT `chk_production_order_put_aways_transaction_type` CHECK (`transaction_type` = 'production_order_put_away')
    );

CREATE TABLE
    IF NOT EXISTS `production_order_put_away_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `production_order_put_away_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'in',
        `production_order_handover_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_production_order_put_away_details_put_away_id` (`production_order_put_away_id`),
        KEY `idx_production_order_put_away_details_handover_detail_id` (`production_order_handover_detail_id`),
        CONSTRAINT `fk_production_order_put_away_details_stock_movement_detail` FOREIGN KEY (`id`, `production_order_put_away_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_production_order_put_away_details_put_away_id` FOREIGN KEY (`production_order_put_away_id`) REFERENCES `production_order_put_aways` (`id`),
        CONSTRAINT `fk_production_order_put_away_details_handover_detail_id` FOREIGN KEY (`production_order_handover_detail_id`) REFERENCES `production_order_handover_details` (`id`),
        CONSTRAINT `chk_production_order_put_away_details_movement_type` CHECK (`movement_type` = 'in')
    );
