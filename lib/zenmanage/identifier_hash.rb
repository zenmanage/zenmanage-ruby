# frozen_string_literal: true

require "digest"

module Zenmanage
  # What a rules file says about the digests it lists in place of the identifiers of its
  # context and segment rules (the `identifier_hash` field).
  #
  # The salt is public: it is in every payload of the environment. Hashing keeps the list of
  # targeted identifiers from being read, but doesn't stop anyone confirming an identifier
  # they already have.
  #
  # @api private
  class IdentifierHash
    # The one algorithm this release can match. Its name covers the whole function: SHA-256 of
    # the UTF-8 bytes of `salt + ":" + identifier`, written as 64 lowercase hex characters.
    ALGORITHM_SHA256 = "sha256"

    # @return [String] the name the file gave, or `""` when it gave none or not a string
    attr_reader :algorithm
    # @return [String] the salt as text, or `""` when the file gave none or not a string
    attr_reader :salt

    # Read the `identifier_hash` field of a rules file.
    #
    # `nil` means the identifiers are not hashed (no marker). Never raises: a marker this
    # release can't use is still a marker, and its context and segment rules then match
    # nothing, while the file's attribute rules, rollouts and flag values keep working.
    #
    # @param marker [Object] the value of the field
    # @return [IdentifierHash, nil]
    def self.from_marker(marker)
      return nil if marker.nil?
      return new("", "") unless marker.is_a?(Hash)

      algorithm = HashAccess.value(marker, :algorithm)
      salt = HashAccess.value(marker, :salt)
      new(algorithm.is_a?(String) ? algorithm : "", salt.is_a?(String) ? salt : "")
    end

    def initialize(algorithm, salt)
      @algorithm = algorithm.freeze
      @salt      = salt.freeze
      freeze
    end

    # Whether this release can hash an identifier the way the file did: not for an algorithm
    # it doesn't know, or a salt that is missing, not a string or empty.
    #
    # @return [Boolean]
    def usable?
      @algorithm == ALGORITHM_SHA256 && !@salt.empty?
    end

    # Lowercase hex of SHA-256(salt + ":" + identifier).
    #
    # The identifier is hashed as the caller gave it: no trimming, case folding or Unicode
    # normalization.
    #
    # @param identifier [String]
    # @return [String]
    def digest(identifier)
      Digest::SHA256.hexdigest("#{utf8(@salt)}:#{utf8(identifier)}")
    end

    private

    # The bytes the format hashes: UTF-8. Text in another encoding is converted, and bytes that
    # aren't valid text become U+FFFD, as JavaScript's `TextEncoder` does for a lone surrogate.
    # Bytes with no encoding (such as a string read in binary mode) are taken to be UTF-8.
    def utf8(text)
      case text.encoding
      when Encoding::UTF_8 then text.scrub("\uFFFD")
      when Encoding::BINARY then text.dup.force_encoding(Encoding::UTF_8).scrub("\uFFFD")
      else text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "\uFFFD")
      end
    end
  end
end
