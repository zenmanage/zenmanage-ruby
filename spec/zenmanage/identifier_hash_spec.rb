# frozen_string_literal: true

RSpec.describe Zenmanage::IdentifierHash do
  hex_salt = "0123456789abcdef0123456789abcdef"
  let(:salt) { hex_salt }

  # The vectors of the parity suite (harness/hashed/vectors.json) that matter most to Ruby's strings: the first five are
  # the examples of the format document, then the ones that would differ if the identifier were trimmed, folded,
  # normalized or cut, and the salts that must be used as text.
  [
    [hex_salt, "user-123",
     "713c00343f48e46d8df004d15f113adefc282f0ee4f911978ac1e5eee565dd63"],
    [hex_salt, "alice@example.com",
     "b1e9eb041fcabf4b96691134e65f11b0d6b22a2783af6f57bb588e921671fe2a"],
    [hex_salt, "Alice@example.com",
     "8604eedc393f685684a24591a7db2341900a115bf77872b0a38d2c4553c359de"],
    [hex_salt, "jürgen-😀",
     "bc8f579e2970c047f464d0be6675fda9c079e6ecb9393065b8502fec30ecaa2b"],
    [hex_salt, " user-123",
     "72e6d1fd45e32ea0a198ddcdf216ffaeddc9c6071e202c4fe746752ecc1f9da4"],
    [hex_salt, "user-123 ",
     "1e3b1ac7e6a051467c3dc76366c49466212b09bd2b16698f15a18bafac1a331d"],
    [hex_salt, "ju\u0308rgen-😀",
     "e1eb3cdc87d434721d16145826d0e6e054c6fd14e831dd4c530d07a8ff0d4e34"],
    [hex_salt, "田中太郎",
     "4f9ca42c7e5c9a1902e227f792b7f1c098a43b88dfeea0a63c5f189c4b711889"],
    [hex_salt, "user:123:abc",
     "2dcf22b69b1a9b4de2b1e902f28b53bc108eb416d71f830b4557eb6545249dd1"],
    [hex_salt, "user\t123\n",
     "c23c088513f38bf29255eb9f2c4d42d21fad741885abe22ec95505490ca5dfec"],
    [hex_salt, "x" * 300,
     "a4cc82dc0f6e1f0ee5ca07663267c7028cbf7e47a70bd6f3ea504657591395be"],
    ["Sälz:with colons ✓", "user-123",
     "dcde83363aa499be5ee0da1d85285c40202326cd9ed5427e57745a2dd41c766f"],
    ["Sälz:with colons ✓", "jürgen-😀",
     "429b6db105ac981552fee72c428b9da6ce0b61e4e60c17c0564c91e1335d90bc"],
    ["ABCDEF0123456789ABCDEF0123456789", "user-123",
     "7d5c99ed6aa1bb12ea095912bac6a3881b7ac16acb2194b7e55e5e3c55f60b67"],
  ].each do |vector_salt, identifier, digest|
    it "hashes #{identifier[0, 20].inspect} with the salt #{vector_salt[0, 12].inspect} as the shared vectors say" do
      expect(described_class.new("sha256", vector_salt).digest(identifier)).to eq(digest)
    end
  end

  describe "#digest" do
    subject(:marker) { described_class.new("sha256", salt) }

    it "hashes text in another encoding as the UTF-8 bytes of the same characters" do
      latin1 = "jürgen".encode("ISO-8859-1")

      expect(marker.digest(latin1)).to eq(marker.digest("jürgen"))
    end

    it "takes text with no encoding to be UTF-8" do
      expect(marker.digest("jürgen".b)).to eq(marker.digest("jürgen"))
    end

    it "hashes bytes that aren't text as U+FFFD, as JavaScript does for a lone surrogate" do
      expect(marker.digest("a\xFFb")).to eq(marker.digest("a\uFFFDb"))
    end

    it "hashes a salt that isn't UTF-8 as the same characters" do
      expect(described_class.new("sha256", "Sälz".encode("ISO-8859-1")).digest("user-123"))
        .to eq(described_class.new("sha256", "Sälz").digest("user-123"))
    end

    it "does not change the identifier it is given" do
      identifier = +"jürgen"

      marker.digest(identifier)

      expect(identifier).to eq("jürgen")
      expect(identifier.encoding).to eq(Encoding::UTF_8)
    end
  end

  describe ".from_marker" do
    it "means no hashing when the file has no marker" do
      expect(described_class.from_marker(nil)).to be_nil
    end

    it "reads the algorithm and the salt, with String or Symbol keys" do
      from_json = described_class.from_marker("algorithm" => "sha256", "salt" => salt)
      from_symbols = described_class.from_marker(algorithm: "sha256", salt: salt)

      expect([from_json.algorithm, from_json.salt]).to eq(["sha256", salt])
      expect([from_symbols.algorithm, from_symbols.salt]).to eq(["sha256", salt])
      expect(from_json).to be_usable
    end

    it "keeps unknown fields from getting in the way" do
      expect(described_class.from_marker("algorithm" => "sha256", "salt" => salt, "rounds" => 3)).to be_usable
    end

    [
      ["an unknown algorithm", { "algorithm" => "sha512", "salt" => "0123456789abcdef0123456789abcdef" }],
      ["no algorithm", { "salt" => "0123456789abcdef0123456789abcdef" }],
      ["an algorithm that isn't text", { "algorithm" => 256, "salt" => "0123456789abcdef0123456789abcdef" }],
      ["a different case of the name", { "algorithm" => "SHA256", "salt" => "0123456789abcdef0123456789abcdef" }],
      ["no salt", { "algorithm" => "sha256" }],
      ["a null salt", { "algorithm" => "sha256", "salt" => nil }],
      ["a salt that isn't text", { "algorithm" => "sha256", "salt" => 12_345 }],
      ["an empty salt", { "algorithm" => "sha256", "salt" => "" }],
      ["a marker that isn't an object", "sha256"],
      ["an empty marker", {}],
      ["a marker that is false", false],
    ].each do |description, marker|
      it "is a marker this release can't use for #{description}" do
        result = described_class.from_marker(marker)

        expect(result).not_to be_nil
        expect(result).not_to be_usable
      end
    end
  end
end
