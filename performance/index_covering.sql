-- Применить после индекса по дате и сохранения промежуточного плана.
CREATE INDEX IF NOT EXISTS shipment_lines_shipment_cover_idx
    ON equipment.shipment_lines (order_id, shipment_no)
    INCLUDE (line_no, shipped_quantity);

ANALYZE equipment.shipment_lines;
