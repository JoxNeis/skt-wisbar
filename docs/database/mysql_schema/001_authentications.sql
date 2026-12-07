CREATE TABLE
    IF NOT EXISTS `users` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `username` VARCHAR(127) NOT NULL,
        `hashed_password` VARCHAR(255) NOT NULL,
        `email` VARCHAR(255) NULL DEFAULT NULL,
        `status` ENUM ('active', 'inactive', 'suspended') NOT NULL DEFAULT 'active',
        `account_role` ENUM ('super_admin', 'admin', 'site_admin', 'normal') NOT NULL DEFAULT 'normal',
        `last_successful_login_at` DATETIME NULL DEFAULT NULL,
        `last_login_attempt_at` DATETIME NULL DEFAULT NULL,
        `failed_login_count` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
        `locked_until` DATETIME NULL DEFAULT NULL,
        `password_changed_at` DATETIME NULL DEFAULT NULL,
        `must_change_password` BOOLEAN NOT NULL DEFAULT FALSE,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        UNIQUE KEY `uq_users_username` (`username`, (NULLIF(`is_deleted`, 1))),
        UNIQUE KEY `uq_users_email` (`email`, (NULLIF(`is_deleted`, 1))),
        KEY `idx_users_account_role_status` (`account_role`, `status`),
        CONSTRAINT `chk_users_email_format` CHECK (
            `email` IS NULL
            OR `email` LIKE '%_@_%._%'
        ),
        CONSTRAINT `chk_users_must_change_password` CHECK (`must_change_password` IN (0, 1))
    );