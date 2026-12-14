-- Запрос 1 из sql/03_queries.sql. Все серии с одинаковыми настройками.
SET jit = off;
SET max_parallel_workers_per_gather = 0;

EXPLAIN (ANALYZE, BUFFERS)
WITH sales_by_product AS (
    SELECT sol.product_id,
           sum(sl.shipped_quantity) AS shipped_units,
           sum(sl.shipped_quantity * sol.unit_price) AS shipment_value_rub
    FROM equipment.shipments AS sh
    INNER JOIN equipment.shipment_lines AS sl
        ON (sl.order_id, sl.shipment_no) = (sh.order_id, sh.shipment_no)
    INNER JOIN equipment.sales_order_lines AS sol
        ON (sol.order_id, sol.line_no) = (sl.order_id, sl.line_no)
    WHERE sh.status = 'shipped'
      AND sh.shipped_on >= DATE '2026-05-01'
      AND sh.shipped_on < DATE '2026-05-08'
    GROUP BY sol.product_id
)
SELECT p.sku, p.product_name, s.shipped_units, s.shipment_value_rub
FROM sales_by_product AS s
INNER JOIN equipment.products AS p USING (product_id)
ORDER BY s.shipment_value_rub DESC, p.sku
LIMIT 5;
