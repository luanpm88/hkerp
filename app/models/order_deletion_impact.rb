# Everything that Order#destroy will take with it, counted before it happens,
# and a JSON copy of those rows written just before it does.
#
# Order#destroy cascades further than it looks (03/11/2026, after order
# HK-202608-180 was deleted by mistake on 02/11):
#   - drafts (orders whose parent_id points here) are destroyed too, and their
#     drafts in turn -- a root order takes every revision with it;
#   - for each of those orders: order_details, deliveries (and their
#     delivery_details), payment_records, notifications (matched on item_id
#     alone, as the association declares) and the order_statuses join rows.
# Delivery notes of OTHER orders can point at these order_details; they are
# not deleted but are left pointing at nothing, which 500s their pages.
class OrderDeletionImpact
  ARCHIVE_DIR = Rails.root.join("log", "deleted_orders")

  attr_reader :order, :order_ids

  def initialize(order)
    @order = order
    @order_ids = collect_order_ids(order.id)
  end

  # Sent back by the warning box's form; DELETE without it is refused.
  def confirm_token
    order.quotation_code.to_s.strip.presence || order.id.to_s
  end

  def confirmed?(typed)
    typed.to_s.strip == confirm_token
  end

  def counts
    @counts ||= {
      revisions:          order_ids.size,
      order_details:      order_detail_ids.size,
      deliveries:         delivery_ids.size,
      delivery_details:   DeliveryDetail.where(delivery_id: delivery_ids).count,
      payment_records:    payment_records.count,
      notifications:      Notification.where(item_id: order_ids).count,
      status_history:     status_rows.size,
      broken_elsewhere:   broken_elsewhere.count,
    }
  end

  def payment_total
    @payment_total ||= payment_records.sum(:amount)
  end

  # Delivery lines on other orders' delivery notes that point at a line this
  # delete removes.
  def broken_elsewhere
    DeliveryDetail.where(order_detail_id: order_detail_ids).where.not(delivery_id: delivery_ids)
  end

  # Writes every row the delete removes to log/deleted_orders/ and returns the
  # path. Raises if the file cannot be written, so the caller does not delete.
  def archive!(user, ip)
    FileUtils.mkdir_p(ARCHIVE_DIR)
    stamp = Time.now.strftime("%Y%m%d-%H%M%S")
    path = ARCHIVE_DIR.join("#{stamp}_order-#{order.id}_#{confirm_token.gsub(/[^\w.-]/, '_')}.json")
    data = {
      deleted_at:            Time.now.iso8601,
      deleted_by:            { id: user.try(:id), email: user.try(:email) },
      ip:                    ip,
      order_id:              order.id,
      quotation_code:        order.quotation_code,
      counts:                counts,
      orders:                rows("orders", "id", order_ids),
      order_details:         rows("order_details", "order_id", order_ids),
      deliveries:            rows("deliveries", "order_id", order_ids),
      delivery_details:      rows("delivery_details", "delivery_id", delivery_ids),
      payment_records:       rows("payment_records", "order_id", order_ids),
      notifications:         rows("notifications", "item_id", order_ids),
      order_statuses_orders: status_rows,
      broken_elsewhere_delivery_detail_ids: broken_elsewhere.pluck(:id),
    }
    File.open(path, "w") { |f| f.write(JSON.pretty_generate(data)) }
    path
  end

  private

  def collect_order_ids(root_id)
    ids = [root_id]
    frontier = [root_id]
    until frontier.empty?
      frontier = Order.where(parent_id: frontier).where.not(id: ids).pluck(:id)
      ids.concat(frontier)
    end
    ids
  end

  def order_detail_ids
    @order_detail_ids ||= OrderDetail.where(order_id: order_ids).pluck(:id)
  end

  def delivery_ids
    @delivery_ids ||= Delivery.where(order_id: order_ids).pluck(:id)
  end

  def payment_records
    PaymentRecord.where(order_id: order_ids)
  end

  def status_rows
    @status_rows ||= rows("order_statuses_orders", "order_id", order_ids)
  end

  def rows(table, column, ids)
    return [] if ids.empty?
    conn = ActiveRecord::Base.connection
    list = ids.map { |i| conn.quote(i) }.join(",")
    conn.select_all("SELECT * FROM #{table} WHERE #{conn.quote_column_name(column)} IN (#{list})").to_a
  end
end
