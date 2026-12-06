class BankAccount < ActiveRecord::Base
  # Ngan hang de chon tren form phieu thu/chi: cac ngan hang con dung, CONG
  # ngan hang ma phieu dang mo dang mang (du da ngung dung).
  #
  # Thieu ve sau la bay mat du lieu: mo sua mot phieu cu cua MSB ma dropdown
  # khong co MSB thi o chon hien "None", bam luu la bank_account_id thanh NULL
  # -- lang le, tren 2.005 phieu cua hai ngan hang da ngung.
  # (Rails 4.2 chua co .or nen viet bang SQL.)
  def self.selectable_for(current_id)
    where("active = ? OR id = ?", true, current_id).order(:id)
  end
end
