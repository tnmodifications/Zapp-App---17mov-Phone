ZappGallery = {}
function ZappGallery.list(src)
    local ok, media = pcall(function() return exports['17mov_Phone']:Gallery_FetchAllMediaBySrc(src) end)
    if not ok or type(media) ~= 'table' then
        error({userMessage=ZappText('gallery_unavailable')},0)
    end
    local photos = {}
    for _, item in ipairs(media) do
        local id, url = tonumber(item.id), ZappService.imageUrl(item.url)
        if item.type == 'image' and id and url and url ~= '' then
            photos[#photos+1] = {id=id,url=url}
        end
    end
    table.sort(photos,function(a,b)return a.id>b.id end)
    return photos
end

function ZappGallery.select(src, id)
    if id == false then return '' end
    local selected = tonumber(id)
    if selected then
        for _, photo in ipairs(ZappGallery.list(src)) do
            if photo.id == selected then return photo.url end
        end
    end
    error({userMessage=ZappText('gallery_own_photo')},0)
end
