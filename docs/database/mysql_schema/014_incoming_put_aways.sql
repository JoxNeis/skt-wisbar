CREATE TABLE
    IF NOT EXISTS `incoming_put_aways` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'incoming_put_away',
        `incoming_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_incoming_put_aways_incoming_id` (`incoming_id`),
        CONSTRAINT `fk_incoming_put_aways_stock_movement` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `stock_movements` (`id`, `transaction_type`),
        CONSTRAINT `fk_incoming_put_aways_incoming_id` FOREIGN KEY (`incoming_id`) REFERENCES `incomings` (`id`),
        CONSTRAINT `chk_incoming_put_aways_transaction_type` CHECK (`transaction_type` = 'incoming_put_away')
    );

CREATE TABLE
    IF NOT EXISTS `incoming_put_away_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `incoming_put_away_id` BIGINT UNSIGNED NOT NULL,
        `movement_type` ENUM ('in', 'out') NOT NULL DEFAULT 'in',
        `incoming_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_incoming_put_away_details_incoming_put_away_id` (`incoming_put_away_id`),
        KEY `idx_incoming_put_away_details_incoming_detail_id` (`incoming_detail_id`),
        CONSTRAINT `fk_incoming_put_away_details_stock_movement_detail` FOREIGN KEY (`id`, `incoming_put_away_id`, `movement_type`) REFERENCES `stock_movement_details` (`id`, `stock_movement_id`, `movement_type`),
        CONSTRAINT `fk_incoming_put_away_details_incoming_put_away_id` FOREIGN KEY (`incoming_put_away_id`) REFERENCES `incoming_put_aways` (`id`),
        CONSTRAINT `fk_incoming_put_away_details_incoming_detail_id` FOREIGN KEY (`incoming_detail_id`) REFERENCES `incoming_details` (`id`),
        CONSTRAINT `chk_incoming_put_away_details_movement_type` CHECK (`movement_type` = 'in')
    );
