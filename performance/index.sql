-- Применить после сохранения плана до оптимизации.
CREATE INDEX IF NOT EXISTS shipments_shipped_on_idx
    ON equipment.shipments (shipped_on) INCLUDE (order_id, shipment_no)
    WHERE status = 'shipped';

ANALYZE equipment.shipments;
