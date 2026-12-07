CREATE TABLE
    IF NOT EXISTS `delivery_notes` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'delivery_note',
        `reference_number` VARCHAR(63) NULL DEFAULT NULL, -- number printed on the sender's own delivery note
        `sender_location_id` BIGINT UNSIGNED NOT NULL,
        `receiver_location_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_delivery_notes_reference_number` (`reference_number`),
        KEY `idx_delivery_notes_sender_location_id` (`sender_location_id`),
        KEY `idx_delivery_notes_receiver_location_id` (`receiver_location_id`),
        CONSTRAINT `fk_delivery_notes_transaction_header` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `transaction_headers` (`id`, `transaction_type`),
        CONSTRAINT `fk_delivery_notes_sender_location_id` FOREIGN KEY (`sender_location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `fk_delivery_notes_receiver_location_id` FOREIGN KEY (`receiver_location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `chk_delivery_notes_sender_not_receiver` CHECK (`sender_location_id` <> `receiver_location_id`)
    );

CREATE TABLE
    IF NOT EXISTS `delivery_note_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `delivery_note_id` BIGINT UNSIGNED NOT NULL,
        `batch_id` BIGINT UNSIGNED NOT NULL,
        `amount` DECIMAL(20, 4) NOT NULL,
        `unit_of_measurement_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_delivery_note_details_delivery_note_id` (`delivery_note_id`),
        KEY `idx_delivery_note_details_batch_id` (`batch_id`),
        KEY `idx_delivery_note_details_unit_of_measurement_id` (`unit_of_measurement_id`),
        CONSTRAINT `fk_delivery_note_details_transaction_line` FOREIGN KEY (`id`, `delivery_note_id`) REFERENCES `transaction_lines` (`id`, `transaction_header_id`),
        CONSTRAINT `fk_delivery_note_details_delivery_note_id` FOREIGN KEY (`delivery_note_id`) REFERENCES `delivery_notes` (`id`),
        CONSTRAINT `fk_delivery_note_details_batch_id` FOREIGN KEY (`batch_id`) REFERENCES `batches` (`id`),
        CONSTRAINT `fk_delivery_note_details_unit_of_measurement_id` FOREIGN KEY (`unit_of_measurement_id`) REFERENCES `unit_of_measurements` (`id`),
        CONSTRAINT `chk_delivery_note_details_amount` CHECK (`amount` > 0)
    );

CREATE TABLE
    IF NOT EXISTS `incomings` (
        `id` BIGINT UNSIGNED NOT NULL,
        `transaction_type` VARCHAR(127) NOT NULL DEFAULT 'incoming',
        `delivery_note_id` BIGINT UNSIGNED NULL DEFAULT NULL,
        `receiver_location_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_incomings_delivery_note_id` (`delivery_note_id`),
        KEY `idx_incomings_receiver_location_id` (`receiver_location_id`),
        CONSTRAINT `fk_incomings_handover` FOREIGN KEY (`id`, `transaction_type`) REFERENCES `handovers` (`id`, `transaction_type`),
        CONSTRAINT `fk_incomings_delivery_note_id` FOREIGN KEY (`delivery_note_id`) REFERENCES `delivery_notes` (`id`),
        CONSTRAINT `fk_incomings_receiver_location_id` FOREIGN KEY (`receiver_location_id`) REFERENCES `locations` (`id`),
        CONSTRAINT `chk_incomings_transaction_type` CHECK (`transaction_type` = 'incoming')
    );

CREATE TABLE
    IF NOT EXISTS `incoming_details` (
        `id` BIGINT UNSIGNED NOT NULL,
        `incoming_id` BIGINT UNSIGNED NOT NULL,
        `delivery_note_detail_id` BIGINT UNSIGNED NOT NULL,
        `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        `deleted_at` DATETIME NULL DEFAULT NULL,
        `is_deleted` TINYINT GENERATED ALWAYS AS ((`deleted_at` IS NOT NULL)) VIRTUAL,
        PRIMARY KEY (`id`),
        KEY `idx_incoming_details_incoming_id` (`incoming_id`),
        KEY `idx_incoming_details_delivery_note_detail_id` (`delivery_note_detail_id`),
        CONSTRAINT `fk_incoming_details_handover_detail` FOREIGN KEY (`id`, `incoming_id`) REFERENCES `handover_details` (`id`, `handover_id`),
        CONSTRAINT `fk_incoming_details_incoming_id` FOREIGN KEY (`incoming_id`) REFERENCES `incomings` (`id`),
        CONSTRAINT `fk_incoming_details_delivery_note_detail_id` FOREIGN KEY (`delivery_note_detail_id`) REFERENCES `delivery_note_details` (`id`)
    );