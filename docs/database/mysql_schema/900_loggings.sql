CREATE TABLE
    IF NOT EXISTS `activity_logs` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `occurred_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        `user_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `action` VARCHAR(63) NOT NULL,
        `entity_type` VARCHAR(127) NULL DEFAULT NULL,
        `entity_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `description` TEXT NULL DEFAULT NULL,
        `old_values` JSON NULL DEFAULT NULL,
        `new_values` JSON NULL DEFAULT NULL,
        `ip_address` VARCHAR(45) NULL DEFAULT NULL,
        `user_agent` VARCHAR(511) NULL DEFAULT NULL,
        `trace_id` VARCHAR(63) NULL DEFAULT NULL,
        PRIMARY KEY (`id`),
        KEY `idx_activity_logs_occurred_at` (`occurred_at`),
        KEY `idx_activity_logs_user_id_occurred_at` (`user_id`, `occurred_at`),
        KEY `idx_activity_logs_entity` (`entity_type`, `entity_id`, `occurred_at`),
        KEY `idx_activity_logs_action_occurred_at` (`action`, `occurred_at`),
        KEY `idx_activity_logs_trace_id` (`trace_id`)
    );

CREATE TABLE
    IF NOT EXISTS `system_logs` (
        `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        `occurred_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        `level` ENUM ('trace', 'debug', 'information', 'warning', 'error', 'critical') NOT NULL,
        `category` VARCHAR(255) NOT NULL,
        `message` TEXT NOT NULL,
        `exception` TEXT NULL DEFAULT NULL,
        `context` JSON NULL DEFAULT NULL,
        `machine_name` VARCHAR(127) NULL DEFAULT NULL,
        `trace_id` VARCHAR(63) NULL DEFAULT NULL,
        PRIMARY KEY (`id`),
        KEY `idx_system_logs_occurred_at` (`occurred_at`),
        KEY `idx_system_logs_level_occurred_at` (`level`, `occurred_at`),
        KEY `idx_system_logs_category_occurred_at` (`category`, `occurred_at`),
        KEY `idx_system_logs_trace_id` (`trace_id`)
    );
