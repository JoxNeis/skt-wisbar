CREATE TABLE
    IF NOT EXISTS `item_conversions` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'item_conversion',
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        CONSTRAINT `fk_item_conversions_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `chk_item_conversions_transaction_type` CHECK (`transaction_type` = 'item_conversion')
    );

CREATE TABLE
    IF NOT EXISTS `item_conversion_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `item_conversion_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL,
        `converted_from_detail_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `converted_from_movement_type` ENUM ('in', 'out') GENERATED ALWAYS AS (IF(`converted_from_detail_id` IS NULL, NULL, 'out')) STORED,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_item_conversion_details_id_conversion_id_movement_type` (`id`, `item_conversion_id`, `movement_type`),
        UNIQUE KEY `uq_item_conversion_details_converted_from_detail_id` (`converted_from_detail_id`),
        KEY `idx_item_conversion_details_item_conversion_id` (`item_conversion_id`),
        KEY `idx_item_conversion_details_converted_from` (`converted_from_detail_id`, `item_conversion_id`, `converted_from_movement_type`),
        CONSTRAINT `fk_item_conversion_details_stock_movement_detail` FOREIGN KEY (`id`, `item_conversion_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_item_conversion_details_item_conversion_id` FOREIGN KEY (`item_conversion_id`) REFERENCES `item_conversions` (`id`),
        CONSTRAINT `fk_item_conversion_details_converted_from` FOREIGN KEY (`converted_from_detail_id`, `item_conversion_id`, `converted_from_movement_type`) REFERENCES `item_conversion_details` (`id`, `item_conversion_id`, `movement_type`),
        CONSTRAINT `chk_item_conversion_details_in_has_source` CHECK (
            (`movement_type` = 'in') = (`converted_from_detail_id` IS NOT NULL)
        )
    );
