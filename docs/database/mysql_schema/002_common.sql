CREATE TABLE
    IF NOT EXISTS `attachments` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `file_name` VARCHAR(255) NOT NULL,
        `alt_name` TEXT NOT NULL,
        `file_extension` VARCHAR(7) NOT NULL,
        `file_address` VARCHAR(511) NOT NULL,
        `mime_type` VARCHAR(255) NOT NULL,
        `file_size` BIGINT UNSIGNED NOT NULL,
        `json`
        `checksum` VARCHAR(255) NULL DEFAULT NULL,
        `checksum_algorithm` VARCHAR(15) NULL DEFAULT NULL,
        `description` TEXT NULL DEFAULT NULL,
        `created_by` BIGINT UNSIGNED NULL DEFAULT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_attachments_file_address` (`file_address`),
        KEY `idx_attachments_mime_type` (`mime_type`),
        KEY `idx_attachments_checksum` (`checksum`),
        KEY `idx_attachments_created_by` (`created_by`),
        CONSTRAINT `fk_attachments_created_by` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`),
        CONSTRAINT `chk_attachments_checksum_pair` CHECK (
            (`checksum` IS NULL) = (`checksum_algorithm` IS NULL)
        )
    );

CREATE TABLE
    IF NOT EXISTS `unit_of_measurements` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `type` ENUM ('length', 'volume', 'weight', 'count') NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `code` VARCHAR(255) NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_unit_of_measurements_id_type` (`id`, `type`),
        UNIQUE KEY `uq_unit_of_measurements_code` (`code`, (NULLIF(`is_deleted`, 1)))
    );
