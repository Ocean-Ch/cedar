#!/usr/bin/env ruby
# Adds files to Cedar.xcodeproj. Usage:
#   ruby scripts/add-files-to-xcodeproj.rb <group-path>:<file1> [<group-path>:<file2> ...]
# group-path is the Xcode group path (e.g. "Cedar/Database/Migrations").
# file is the on-disk path relative to repo root.
# Creates any missing groups along the way.

require 'xcodeproj'

PROJECT_PATH = File.expand_path("../Cedar.xcodeproj", __dir__)
project = Xcodeproj::Project.open(PROJECT_PATH)
target = project.targets.find { |t| t.name == "Cedar" }

def find_or_create_group(project, parts)
  group = project.main_group
  parts.each do |name|
    child = group.children.find { |c| c.respond_to?(:children) && c.display_name == name }
    if child.nil?
      child = group.new_group(name, name)
    end
    group = child
  end
  group
end

ARGV.each do |arg|
  group_path, file_path = arg.split(":", 2)
  abs_path = File.expand_path("../#{file_path}", __dir__)
  unless File.exist?(abs_path)
    warn "Missing file on disk: #{abs_path}"
    exit 1
  end

  parts = group_path.split("/")
  group = find_or_create_group(project, parts)

  # skip if already present
  existing = group.files.find { |f| File.basename(f.real_path.to_s) == File.basename(abs_path) }
  if existing
    puts "Skipping (already in project): #{file_path}"
    next
  end

  file_ref = group.new_reference(abs_path)
  file_ref.last_known_file_type = "sourcecode.swift" if file_path.end_with?(".swift")
  file_ref.last_known_file_type = "text.html" if file_path.end_with?(".html")

  is_source = file_path.end_with?(".swift")
  if is_source
    target.source_build_phase.add_file_reference(file_ref)
  else
    target.resources_build_phase.add_file_reference(file_ref)
  end

  puts "Added: #{file_path} -> #{group_path}"
end

project.save
puts "Saved project."
