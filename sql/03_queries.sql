-- 1. CTE. Топ-5 товаров по стоимости отгрузок за 1–7 мая 2026 года.
-- Историческая цена берётся из строки заказа. Отгрузки суммируются по позициям.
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

-- 2. INNER JOIN и LEFT JOIN. Состояние расчётов по неотменённым заказам
-- за 1–7 мая 2026 года.
WITH selected_orders AS (
    SELECT order_id, order_number, customer_id, ordered_on
    FROM equipment.sales_orders
    WHERE status <> 'cancelled'
      AND ordered_on >= DATE '2026-05-01'
      AND ordered_on < DATE '2026-05-08'
),
order_totals AS (
    SELECT sol.order_id, sum(sol.quantity * sol.unit_price) AS order_value_rub
    FROM equipment.sales_order_lines AS sol
    INNER JOIN selected_orders AS o USING (order_id)
    GROUP BY sol.order_id
),
confirmed_payments AS (
    SELECT p.order_id, sum(p.amount) AS paid_rub
    FROM equipment.payments AS p
    INNER JOIN selected_orders AS o USING (order_id)
    WHERE p.status = 'confirmed'
    GROUP BY p.order_id
)
SELECT o.order_number, o.ordered_on, c.customer_name,
       totals.order_value_rub,
       coalesce(paid.paid_rub, 0) AS paid_rub,
       totals.order_value_rub - coalesce(paid.paid_rub, 0) AS balance_rub,
       CASE
           WHEN paid.paid_rub IS NULL THEN 'Не оплачен'
           WHEN paid.paid_rub < totals.order_value_rub THEN 'Оплачен частично'
           WHEN paid.paid_rub = totals.order_value_rub THEN 'Оплачен'
           ELSE 'Переплата'
       END AS payment_status
FROM selected_orders AS o
INNER JOIN equipment.customers AS c USING (customer_id)
INNER JOIN order_totals AS totals USING (order_id)
LEFT JOIN confirmed_payments AS paid USING (order_id)
ORDER BY o.ordered_on DESC, o.order_id DESC;

-- 3. Оконные функции. Накопленная стоимость отгрузок и изменение за день
-- по каждому складу. Календарь сохраняет дни без отгрузок.
WITH calendar AS (
    SELECT DATE '2026-05-01' + day_offset AS day
    FROM generate_series(0, 6) AS days(day_offset)
),
daily_shipments AS (
    SELECT sh.warehouse_id, sh.shipped_on AS day,
           sum(sl.shipped_quantity * sol.unit_price) AS daily_value_rub
    FROM equipment.shipments AS sh
    INNER JOIN equipment.shipment_lines AS sl
        ON (sl.order_id, sl.shipment_no) = (sh.order_id, sh.shipment_no)
    INNER JOIN equipment.sales_order_lines AS sol
        ON (sol.order_id, sol.line_no) = (sl.order_id, sl.line_no)
    WHERE sh.status = 'shipped'
      AND sh.shipped_on >= DATE '2026-05-01'
      AND sh.shipped_on < DATE '2026-05-08'
    GROUP BY sh.warehouse_id, sh.shipped_on
),
warehouse_calendar AS (
    SELECT w.warehouse_id, w.warehouse_code, c.day,
           coalesce(s.daily_value_rub, 0) AS daily_value_rub
    FROM equipment.warehouses AS w
    CROSS JOIN calendar AS c
    LEFT JOIN daily_shipments AS s
        ON (s.warehouse_id, s.day) = (w.warehouse_id, c.day)
)
SELECT warehouse_code, day, daily_value_rub,
       sum(daily_value_rub) OVER (
           PARTITION BY warehouse_id ORDER BY day
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
       ) AS cumulative_rub,
       daily_value_rub - lag(daily_value_rub) OVER (
           PARTITION BY warehouse_id ORDER BY day
       ) AS change_from_previous_day_rub
FROM warehouse_calendar
ORDER BY warehouse_code, day;

-- 4. Поступления от поставщиков за 1–7 мая 2026 года.
SELECT s.supplier_code, s.supplier_name, w.warehouse_code,
       count(DISTINCT p.purchase_id) AS received_purchases,
       sum(pol.quantity) AS received_units,
       sum(pol.quantity * pol.unit_cost) AS purchase_value_rub
FROM equipment.purchase_orders AS p
INNER JOIN equipment.purchase_order_lines AS pol USING (purchase_id)
INNER JOIN equipment.suppliers AS s USING (supplier_id)
INNER JOIN equipment.warehouses AS w USING (warehouse_id)
WHERE p.status = 'received'
  AND p.received_on >= DATE '2026-05-01'
  AND p.received_on < DATE '2026-05-08'
GROUP BY s.supplier_code, s.supplier_name, w.warehouse_code
ORDER BY purchase_value_rub DESC, s.supplier_code, w.warehouse_code
LIMIT 10;
