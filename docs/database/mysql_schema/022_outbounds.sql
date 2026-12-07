CREATE TABLE
    IF NOT EXISTS `outbounds` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'outbound',
        `delivery_note_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_outbounds_delivery_note_id` (`delivery_note_id`),
        CONSTRAINT `fk_outbounds_request` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `requests` (`id`, `transaction_type`),
        CONSTRAINT `fk_outbounds_delivery_note_id` FOREIGN KEY (`delivery_note_id`) REFERENCES `delivery_notes` (`id`),
        CONSTRAINT `chk_outbounds_transaction_type` CHECK (`transaction_type` = 'outbound')
    );

CREATE TABLE
    IF NOT EXISTS `outbound_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `outbound_id` BIGINT UNSIGNED NOT NULL,
        `delivery_note_detail_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_outbound_details_outbound_id` (`outbound_id`),
        KEY `idx_outbound_details_delivery_note_detail_id` (`delivery_note_detail_id`),
        CONSTRAINT `fk_outbound_details_request_detail` FOREIGN KEY (`id`, `outbound_id`) REFERENCES `request_details` (`id`, `request_id`),
        CONSTRAINT `fk_outbound_details_outbound_id` FOREIGN KEY (`outbound_id`) REFERENCES `outbounds` (`id`),
        CONSTRAINT `fk_outbound_details_delivery_note_detail_id` FOREIGN KEY (`delivery_note_detail_id`) REFERENCES `delivery_note_details` (`id`)
    );

CREATE TABLE
    IF NOT EXISTS `outbound_pickings` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'outbound_picking',
        `outbound_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_outbound_pickings_outbound_id` (`outbound_id`),
        CONSTRAINT `fk_outbound_pickings_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_outbound_pickings_outbound_id` FOREIGN KEY (`outbound_id`) REFERENCES `outbounds` (`id`),
        CONSTRAINT `chk_outbound_pickings_transaction_type` CHECK (`transaction_type` = 'outbound_picking')
    );

CREATE TABLE
    IF NOT EXISTS `outbound_picking_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `outbound_picking_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'out',
        `outbound_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_outbound_picking_details_outbound_picking_id` (`outbound_picking_id`),
        KEY `idx_outbound_picking_details_outbound_detail_id` (`outbound_detail_id`),
        CONSTRAINT `fk_outbound_picking_details_stock_movement_detail` FOREIGN KEY (`id`, `outbound_picking_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_outbound_picking_details_outbound_picking_id` FOREIGN KEY (`outbound_picking_id`) REFERENCES `outbound_pickings` (`id`),
        CONSTRAINT `fk_outbound_picking_details_outbound_detail_id` FOREIGN KEY (`outbound_detail_id`) REFERENCES `outbound_details` (`id`),
        CONSTRAINT `chk_outbound_picking_details_movement_type` CHECK (`movement_type` = 'out')
    );
