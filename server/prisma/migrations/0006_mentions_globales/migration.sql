-- Une ligne par mention encore non lue. La lecture retire les seules lignes du lecteur.
CREATE TABLE unread_chat_mentions (
    world_id integer NOT NULL,
    holding_id bigint NOT NULL,
    message_id bigint NOT NULL REFERENCES chat_messages(id) ON DELETE CASCADE,
    PRIMARY KEY (world_id, holding_id, message_id),
    FOREIGN KEY (world_id, holding_id) REFERENCES holdings(world_id, id) ON DELETE CASCADE
);
