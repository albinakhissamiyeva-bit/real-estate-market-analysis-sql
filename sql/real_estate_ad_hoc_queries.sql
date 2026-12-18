/* Проект первого модуля: анализ данных для агентства недвижимости
 * Часть 2. Решаем ad hoc задачи
 * 
 * Автор: Хисамиева Альбина
 * Дата: 06.07.2026
*/



-- Задача 1: Время активности объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS (
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
),
-- Определим id региона (Санкт-Петербург) и id типа объявления ('город') один раз,
-- чтобы дальше фильтровать и категоризировать по первичным ключам, а не по текстовым
-- значениям, где могут встречаться дубликаты:
ids AS (
    SELECT
        (SELECT city_id FROM real_estate.city WHERE city = 'Санкт-Петербург') AS spb_city_id,
        (SELECT type_id FROM real_estate.type WHERE type = 'город') AS city_type_id
),
-- Оставим только объявления о продаже за 2015-2018 годы и уберём выбросы:
filtered_ads AS (
    SELECT
        a.id,
        a.first_day_exposition,
        a.days_exposition,
        a.last_price,
        f.total_area,
        f.rooms,
        f.balcony,
        f.city_id
    FROM real_estate.advertisement a
    JOIN real_estate.flats f ON a.id = f.id
    WHERE
        a.id IN (SELECT id FROM filtered_id)
        AND f.type_id = (SELECT city_type_id FROM ids)
        AND EXTRACT(YEAR FROM a.first_day_exposition) BETWEEN 2015 AND 2018
),
-- Присвоим каждому объявлению регион (по city_id, а не по названию) и категорию активности:
categorized AS (
    SELECT
        *,
        CASE
            WHEN city_id = (SELECT spb_city_id FROM ids) THEN 'Санкт-Петербург'
            ELSE 'ЛенОбл'
        END AS region,
        CASE
            WHEN days_exposition IS NULL THEN 'non category'
            WHEN days_exposition BETWEEN 1 AND 30 THEN '1-30 days'
            WHEN days_exposition BETWEEN 31 AND 90 THEN '31-90 days'
            WHEN days_exposition BETWEEN 91 AND 180 THEN '91-180 days'
            WHEN days_exposition >= 181 THEN '181+ days'
        END AS activity_category
    FROM filtered_ads
)
-- Итоговая агрегация по регионам и категориям активности.
-- Добавили долю объявлений от общего количества объявлений в регионе (в сумме по региону = 100%),
-- рассчитанную с помощью оконной функции SUM() OVER (PARTITION BY region):
SELECT
    region,
    activity_category,
    COUNT(id) AS ads_count,
    ROUND(
        COUNT(id) * 100.0 / SUM(COUNT(id)) OVER (PARTITION BY region),
        2
    ) AS ads_share_in_region,
    ROUND(AVG(last_price / total_area)::numeric, 2) AS avg_price_per_m2,
    ROUND(AVG(total_area)::numeric, 2) AS avg_total_area,
    ROUND(AVG(rooms)::numeric, 2) AS avg_rooms,
    ROUND(AVG(balcony)::numeric, 2) AS avg_balcony
FROM categorized
GROUP BY region, activity_category
ORDER BY region, activity_category;



-- Задача 2: Сезонность объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS (
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
),
-- Оставим объявления о продаже в городах, опубликованные в 2015-2018 годах, без выбросов.
-- Важно: здесь НЕ фильтруем по days_exposition IS NOT NULL, т.к. для статистики публикаций
-- нужны ВСЕ опубликованные объявления, независимо от того, сняты они с публикации или нет.
-- Также убрали условие на год снятия объявления: месяц снятия учитываем независимо от того,
-- в каком году оно произошло, важно лишь чтобы публикация была в 2015-2018 годах:
filtered_ads AS (
    SELECT
        a.id,
        a.first_day_exposition,
        a.days_exposition,
        a.last_price,
        f.total_area,
        EXTRACT(MONTH FROM a.first_day_exposition)::int AS month_publish,
        EXTRACT(MONTH FROM (a.first_day_exposition + a.days_exposition * INTERVAL '1 day'))::int AS month_remove
    FROM real_estate.advertisement a
    JOIN real_estate.flats f ON a.id = f.id
    JOIN real_estate.type t ON f.type_id = t.type_id
    WHERE
        a.id IN (SELECT id FROM filtered_id)
        AND t.type = 'город'
        AND EXTRACT(YEAR FROM a.first_day_exposition) BETWEEN 2015 AND 2018
),
-- Статистика по месяцу публикации (все опубликованные объявления):
publish_stats AS (
    SELECT
        month_publish AS month_num,
        'публикация' AS period_type,
        COUNT(id) AS ads_count,
        ROUND(AVG(last_price / total_area)::numeric, 2) AS avg_price_per_m2,
        ROUND(AVG(total_area)::numeric, 2) AS avg_total_area
    FROM filtered_ads
    GROUP BY month_publish
),
-- Статистика по месяцу снятия (только те объявления, что уже сняты с публикации):
remove_stats AS (
    SELECT
        month_remove AS month_num,
        'снятие' AS period_type,
        COUNT(id) AS ads_count,
        ROUND(AVG(last_price / total_area)::numeric, 2) AS avg_price_per_m2,
        ROUND(AVG(total_area)::numeric, 2) AS avg_total_area
    FROM filtered_ads
    WHERE days_exposition IS NOT NULL
    GROUP BY month_remove
),
-- Объединяем результаты в одну таблицу:
united AS (
    SELECT * FROM publish_stats
    UNION ALL
    SELECT * FROM remove_stats
)
-- Заменяем номер месяца на название (CASE WHEN), а для сортировки по порядку месяцев
-- используем исходный числовой алиас month_num, не выводя его в SELECT:
SELECT
    CASE month_num
        WHEN 1 THEN 'январь'
        WHEN 2 THEN 'февраль'
        WHEN 3 THEN 'март'
        WHEN 4 THEN 'апрель'
        WHEN 5 THEN 'май'
        WHEN 6 THEN 'июнь'
        WHEN 7 THEN 'июль'
        WHEN 8 THEN 'август'
        WHEN 9 THEN 'сентябрь'
        WHEN 10 THEN 'октябрь'
        WHEN 11 THEN 'ноябрь'
        WHEN 12 THEN 'декабрь'
    END AS month,
    period_type,
    ads_count,
    avg_price_per_m2,
    avg_total_area
FROM united
ORDER BY period_type, month_num;
