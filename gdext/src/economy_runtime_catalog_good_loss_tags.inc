    _good_loss_tag_ids.clear();
    _good_loss_tag_offsets.assign(goods + 1, 0);
    _good_loss_tag_indices.clear();
    if (!good_semantic_tag_offsets.empty() || !good_semantic_tags.empty()) {
        if (good_semantic_tag_offsets.size() != goods + 1 ||
            good_semantic_tag_offsets[0] != 0 ||
            good_semantic_tag_offsets.back() !=
                static_cast<int32_t>(good_semantic_tags.size())) {
            error = "good_semantic_tags_invalid";
            return false;
        }
        std::vector<std::string> unique_tags = good_semantic_tags;
        std::sort(unique_tags.begin(), unique_tags.end());
        unique_tags.erase(std::unique(unique_tags.begin(), unique_tags.end()),
            unique_tags.end());
        _good_loss_tag_ids = std::move(unique_tags);
        std::unordered_map<std::string, int32_t> tag_to_id;
        tag_to_id.reserve(_good_loss_tag_ids.size());
        for (size_t i = 0; i < _good_loss_tag_ids.size(); ++i) {
            if (_good_loss_tag_ids[i].empty()) {
                error = "good_semantic_tags_empty";
                return false;
            }
            tag_to_id[_good_loss_tag_ids[i]] = static_cast<int32_t>(i);
        }
        for (size_t g = 0; g < goods; ++g) {
            const int32_t begin = good_semantic_tag_offsets[g];
            const int32_t end = good_semantic_tag_offsets[g + 1];
            if (begin < 0 || end < begin ||
                end > static_cast<int32_t>(good_semantic_tags.size())) {
                error = "good_semantic_tags_offsets_invalid";
                return false;
            }
            for (int32_t k = begin; k < end; ++k) {
                const auto it = tag_to_id.find(good_semantic_tags[static_cast<size_t>(k)]);
                if (it != tag_to_id.end()) {
                    _good_loss_tag_indices.push_back(it->second);
                }
            }
            _good_loss_tag_offsets[g + 1] =
                static_cast<int32_t>(_good_loss_tag_indices.size());
        }
    }
