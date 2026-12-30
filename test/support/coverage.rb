require "coverage"
require "fileutils"

module DCPCoverage
  class << self
    def start
      Coverage.start(lines: true, branches: true)
      at_exit { report }
    end

    def report
      root = File.expand_path("../..", __dir__)
      lib_root = File.join(root, "lib") + File::SEPARATOR
      files = collect(root, lib_root)
      lines_total = lines_hit = branches_total = branches_hit = 0
      files.each_value do |data|
        lines_total += data[:lines_total]
        lines_hit += data[:lines_hit]
        branches_total += data[:branches_total]
        branches_hit += data[:branches_hit]
      end
      line_pct = lines_total.zero? ? 100.0 : 100.0 * lines_hit / lines_total
      branch_pct = branches_total.zero? ? 100.0 : 100.0 * branches_hit / branches_total
      puts format("COVERAGE files=%d lines=%d/%d (%.2f%%) branches=%d/%d (%.2f%%)",
                  files.size, lines_hit, lines_total, line_pct, branches_hit, branches_total, branch_pct)
      write_report(root, files, line_pct, branch_pct)
      enforce!("line", line_pct, ENV.fetch("COVERAGE_MIN_LINES", "97.0"))
      enforce!("branch", branch_pct, ENV.fetch("COVERAGE_MIN_BRANCHES", "90.0"))
    end

    private

    def collect(root, lib_root)
      files = {}
      Coverage.result.each do |path, data|
        absolute = File.expand_path(path)
        next unless absolute.start_with?(lib_root)

        relative = absolute.delete_prefix(root + "/")
        lines = data[:lines] || []
        branches = data[:branches] || {}
        files[relative] = summarize(lines, branches)
      end
      Dir[File.join(root, "lib/**/*.rb")].each do |absolute|
        relative = File.expand_path(absolute).delete_prefix(root + "/")
        next if files.key?(relative)

        source = File.readlines(absolute, chomp: true)
        executable = source.count { |line| !line.strip.empty? && !line.strip.start_with?("#") }
        files[relative] = {
          lines_hit: 0, lines_total: executable, branches_hit: 0, branches_total: 0,
          uncovered_lines: [], uncovered_branches: [], unloaded: true
        }
      end
      files
    end

    def summarize(lines, branches)
      hit = 0
      total = 0
      uncovered = []
      lines.each_with_index do |value, index|
        next if value.nil?

        total += 1
        if value.positive?
          hit += 1
        else
          uncovered << (index + 1)
        end
      end
      branch_hit = 0
      branch_total = 0
      branch_miss = []
      branches.each_value do |entries|
        entries.each do |key, value|
          branch_total += 1
          if value.positive?
            branch_hit += 1
          else
            branch_miss << key.join(":")
          end
        end
      end
      {
        lines_hit: hit, lines_total: total, branches_hit: branch_hit, branches_total: branch_total,
        uncovered_lines: uncovered, uncovered_branches: branch_miss, unloaded: false
      }
    end

    def write_report(root, files, line_pct, branch_pct)
      directory = File.join(root, "coverage")
      FileUtils.mkdir_p(directory)
      rows = files.sort_by { |name, data| [ratio(data[:lines_hit], data[:lines_total]), name] }
      report = ["COVERAGE lines=#{format('%.2f', line_pct)}% branches=#{format('%.2f', branch_pct)}%", ""]
      rows.each do |name, data|
        next if data[:lines_hit] == data[:lines_total] && data[:branches_hit] == data[:branches_total]

        report << format("%6.1f%% lines %3d/%3d  %6.1f%% branches %3d/%3d  %s%s",
                         ratio(data[:lines_hit], data[:lines_total]) * 100, data[:lines_hit], data[:lines_total],
                         ratio(data[:branches_hit], data[:branches_total]) * 100, data[:branches_hit], data[:branches_total],
                         name, data[:unloaded] ? " (UNLOADED)" : "")
        report << "  uncovered lines: #{data[:uncovered_lines].join(', ')}" unless data[:uncovered_lines].empty?
        report << "  uncovered branches: #{data[:uncovered_branches].join(', ')}" unless data[:uncovered_branches].empty?
      end
      File.write(File.join(directory, "summary.txt"), report.join("\n") + "\n")
    end

    def ratio(hit, total)
      total.zero? ? 1.0 : hit.to_f / total
    end

    def enforce!(kind, actual, minimum)
      min = Float(minimum)
      return if actual >= min

      abort format("COVERAGE FAIL: %s coverage %.2f%% is below required %.2f%%", kind, actual, min)
    end
  end
end

DCPCoverage.start
