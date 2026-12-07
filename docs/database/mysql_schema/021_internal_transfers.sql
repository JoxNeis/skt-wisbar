CREATE TABLE
    IF NOT EXISTS `internal_transfers` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'internal_transfer',
        `destination_warehouse_facility_id` BIGINT UNSIGNED NOT NULL,
        `quality_inspection_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfers_destination_warehouse_facility_id` (`destination_warehouse_facility_id`),
        KEY `idx_internal_transfers_quality_inspection_id` (`quality_inspection_id`),
        CONSTRAINT `fk_internal_transfers_request` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `requests` (`id`, `transaction_type`),
        CONSTRAINT `fk_internal_transfers_destination_warehouse_facility_id` FOREIGN KEY (`destination_warehouse_facility_id`) REFERENCES `warehouse_facilities` (`id`),
        CONSTRAINT `fk_internal_transfers_quality_inspection_id` FOREIGN KEY (`quality_inspection_id`) REFERENCES `quality_inspections` (`id`),
        CONSTRAINT `chk_internal_transfers_transaction_type` CHECK (`transaction_type` = 'internal_transfer')
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `internal_transfer_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_details_internal_transfer_id` (`internal_transfer_id`),
        CONSTRAINT `fk_internal_transfer_details_request_detail` FOREIGN KEY (`id`, `internal_transfer_id`) REFERENCES `request_details` (`id`, `request_id`),
        CONSTRAINT `fk_internal_transfer_details_internal_transfer_id` FOREIGN KEY (`internal_transfer_id`) REFERENCES `internal_transfers` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_pickings` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'internal_transfer_picking',
        `internal_transfer_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_pickings_internal_transfer_id` (`internal_transfer_id`),
        CONSTRAINT `fk_internal_transfer_pickings_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_internal_transfer_pickings_internal_transfer_id` FOREIGN KEY (`internal_transfer_id`) REFERENCES `internal_transfers` (`id`),
        CONSTRAINT `chk_internal_transfer_pickings_transaction_type` CHECK (`transaction_type` = 'internal_transfer_picking')
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_picking_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `internal_transfer_picking_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'out',
        `internal_transfer_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_picking_details_picking_id` (`internal_transfer_picking_id`),
        KEY `idx_internal_transfer_picking_details_transfer_detail_id` (`internal_transfer_detail_id`),
        CONSTRAINT `fk_internal_transfer_picking_details_stock_movement_detail` FOREIGN KEY (`id`, `internal_transfer_picking_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_internal_transfer_picking_details_picking_id` FOREIGN KEY (`internal_transfer_picking_id`) REFERENCES `internal_transfer_pickings` (`id`),
        CONSTRAINT `fk_internal_transfer_picking_details_transfer_detail_id` FOREIGN KEY (`internal_transfer_detail_id`) REFERENCES `internal_transfer_details` (`id`),
        CONSTRAINT `chk_internal_transfer_picking_details_movement_type` CHECK (`movement_type` = 'out')
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_handovers` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'internal_transfer_handover',
        `internal_transfer_picking_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_handovers_picking_id` (`internal_transfer_picking_id`),
        CONSTRAINT `fk_internal_transfer_handovers_handover` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `handovers` (`id`, `transaction_type`),
        CONSTRAINT `fk_internal_transfer_handovers_picking_id` FOREIGN KEY (`internal_transfer_picking_id`) REFERENCES `internal_transfer_pickings` (`id`),
        CONSTRAINT `chk_internal_transfer_handovers_transaction_type` CHECK (`transaction_type` = 'internal_transfer_handover')
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_handover_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `internal_transfer_handover_id` BIGINT UNSIGNED NOT NULL,
        `internal_transfer_picking_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_handover_details_handover_id` (`internal_transfer_handover_id`),
        KEY `idx_internal_transfer_handover_details_picking_detail_id` (`internal_transfer_picking_detail_id`),
        CONSTRAINT `fk_internal_transfer_handover_details_handover_detail` FOREIGN KEY (`id`, `internal_transfer_handover_id`) REFERENCES `handover_details` (`id`, `handover_id`),
        CONSTRAINT `fk_internal_transfer_handover_details_handover_id` FOREIGN KEY (`internal_transfer_handover_id`) REFERENCES `internal_transfer_handovers` (`id`),
        CONSTRAINT `fk_internal_transfer_handover_details_picking_detail_id` FOREIGN KEY (`internal_transfer_picking_detail_id`) REFERENCES `internal_transfer_picking_details` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_put_aways` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'internal_transfer_put_away',
        `internal_transfer_handover_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_put_aways_handover_id` (`internal_transfer_handover_id`),
        CONSTRAINT `fk_internal_transfer_put_aways_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_internal_transfer_put_aways_handover_id` FOREIGN KEY (`internal_transfer_handover_id`) REFERENCES `internal_transfer_handovers` (`id`),
        CONSTRAINT `chk_internal_transfer_put_aways_transaction_type` CHECK (`transaction_type` = 'internal_transfer_put_away')
    );

CREATE TABLE
    IF NOT EXISTS `internal_transfer_put_away_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `internal_transfer_put_away_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'in',
        `internal_transfer_handover_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_internal_transfer_put_away_details_put_away_id` (`internal_transfer_put_away_id`),
        KEY `idx_internal_transfer_put_away_details_handover_detail_id` (`internal_transfer_handover_detail_id`),
        CONSTRAINT `fk_internal_transfer_put_away_details_stock_movement_detail` FOREIGN KEY (`id`, `internal_transfer_put_away_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_internal_transfer_put_away_details_put_away_id` FOREIGN KEY (`internal_transfer_put_away_id`) REFERENCES `internal_transfer_put_aways` (`id`),
        CONSTRAINT `fk_internal_transfer_put_away_details_handover_detail_id` FOREIGN KEY (`internal_transfer_handover_detail_id`) REFERENCES `internal_transfer_handover_details` (`id`),
        CONSTRAINT `chk_internal_transfer_put_away_details_movement_type` CHECK (`movement_type` = 'in')
    );
