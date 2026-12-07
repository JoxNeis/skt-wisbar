CREATE TABLE
    IF NOT EXISTS `document_settings` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `transaction_type` VARCHAR(127) NOT NULL,
        `prefix` VARCHAR(31) NOT NULL,
        `sequence_digits` TINYINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_document_settings_transaction_type` (`transaction_type`),
        UNIQUE KEY `uq_document_settings_prefix` (`prefix`),
        CONSTRAINT `chk_document_settings_sequence_digits` CHECK (`sequence_digits` BETWEEN 1 AND 20)
    );

CREATE TABLE
    IF NOT EXISTS `transaction_headers` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `uuid` CHAR(36) NOT NULL,
        `document_number` VARCHAR(63) NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL,
        `status` ENUM ('draft', 'submitted', 'approved', 'posted', 'cancelled') NOT NULL DEFAULT 'draft',
        `posted_at` DATETIME NULL DEFAULT NULL,
        `cancelled_at` DATETIME NULL DEFAULT NULL,
        `remarks` TEXT NULL DEFAULT NULL,
        `payload` JSON NOT NULL,
        `payload_checksum` VARCHAR(255) NOT NULL,
        `payload_checksum_algorithm` VARCHAR(15) NOT NULL,
        `local_datetime` DATETIME NOT NULL,
        `local_time_zone` VARCHAR(63) NOT NULL,
        `local_date` DATE GENERATED ALWAYS AS (CAST(`local_datetime` AS DATE)) STORED,
        `created_by` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_transaction_headers_id_transaction_type` (`id`, `transaction_type`),
        UNIQUE KEY `uq_transaction_headers_uuid` (`uuid`),
        UNIQUE KEY `uq_transaction_headers_document_number` (`document_number`),
        KEY `idx_transaction_headers_transaction_type_created_at` (`transaction_type`, `created_at`),
        KEY `idx_transaction_headers_transaction_type_local_date` (`transaction_type`, `local_date`),
        KEY `idx_transaction_headers_transaction_type_status` (`transaction_type`, `status`),
        KEY `idx_transaction_headers_created_by` (`created_by`),
        CONSTRAINT `fk_transaction_headers_transaction_type` FOREIGN KEY (`transaction_type`) REFERENCES `document_settings` (`transaction_type`),
        CONSTRAINT `fk_transaction_headers_created_by` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`),
        CONSTRAINT `chk_transaction_headers_posted_at` CHECK (
            `status` <> 'posted'
            OR `posted_at` IS NOT NULL
        ),
        CONSTRAINT `chk_transaction_headers_not_posted_before_posting` CHECK (
            `status` NOT IN ('draft', 'submitted', 'approved')
            OR `posted_at` IS NULL
        ),
        CONSTRAINT `chk_transaction_headers_cancelled_at` CHECK (
            (`status` = 'cancelled') = (`cancelled_at` IS NOT NULL)
        )
    );

CREATE TABLE
    IF NOT EXISTS `transaction_lines` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `transaction_header_id` BIGINT UNSIGNED NOT NULL,
        `line_number` INT UNSIGNED NOT NULL,
        `remarks` TEXT NULL DEFAULT NULL,
        `payload` JSON NOT NULL,
        `payload_checksum` VARCHAR(255) NOT NULL,
        `payload_checksum_algorithm` VARCHAR(15) NOT NULL,
        `created_by` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_transaction_lines_id_transaction_header_id` (`id`, `transaction_header_id`),
        UNIQUE KEY `uq_transaction_lines_header_line_number` (`transaction_header_id`, `line_number`),
        KEY `idx_transaction_lines_created_by` (`created_by`),
        CONSTRAINT `fk_transaction_lines_transaction_header_id` FOREIGN KEY (`transaction_header_id`) REFERENCES `transaction_headers` (`id`),
        CONSTRAINT `fk_transaction_lines_created_by` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`),
        CONSTRAINT `chk_transaction_lines_line_number` CHECK (`line_number` >= 1)
    );

CREATE TABLE
    IF NOT EXISTS `transaction_signatures` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `transaction_header_id` BIGINT UNSIGNED NOT NULL,
        `remarks` TEXT NULL DEFAULT NULL,
        `signed_by` BIGINT UNSIGNED NOT NULL,
        `signed_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `payload` JSON NOT NULL,
        `payload_checksum` VARCHAR(255) NOT NULL,
        `payload_checksum_algorithm` VARCHAR(15) NOT NULL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_transaction_signatures_header_signed_by` (`transaction_header_id`, `signed_by`),
        KEY `idx_transaction_signatures_signed_by` (`signed_by`),
        CONSTRAINT `fk_transaction_signatures_transaction_header_id` FOREIGN KEY (`transaction_header_id`) REFERENCES `transaction_headers` (`id`),
        CONSTRAINT `fk_transaction_signatures_signed_by` FOREIGN KEY (`signed_by`) REFERENCES `users` (`id`)
    );