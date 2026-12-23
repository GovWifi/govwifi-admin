class ChangeCertificatesCharsetToUtf8Mb4 < ActiveRecord::Migration[6.1]
  def up
    # Convert existing rows from utf8mb3 to utf8mb4 so the stored encoding
    # matches the column's new charset. The DB connection charset is utf8mb3
    # (config/database.yml), and utf8mb3 is a strict subset of utf8mb4, so this
    # is a lossless byte-for-byte conversion -- no existing data is lost.
    execute("UPDATE certificates SET content = CONVERT(content USING utf8mb4)")

    # change_column_charset only alters the column definition; it does not
    # touch stored data, so convert first, then widen the charset.
    change_table :certificates do |t|
      t.change_column_charset :content, "utf8mb4"
    end
  end

  def down
    change_table :certificates do |t|
      t.change_column_charset :content, "utf8mb3"
    end
  end
end
