create database ss15_social_network_db;
use ss15_social_network_db;

-- 1. bảng users
create table users (
    user_id int primary key auto_increment,
    username varchar(50) not null unique,
    password varchar(255) not null,
    email varchar(100) not null unique,
    created_at datetime default current_timestamp
);

-- 2. bảng posts
create table posts (
    post_id int primary key auto_increment,
    user_id int not null,
    content text not null,
    like_count int default 0,
    comment_count int default 0,
    created_at datetime default current_timestamp,
    constraint fk_posts_users foreign key (user_id) references users(user_id)
);

alter table posts add fulltext(content);

-- 3. bảng comments
create table comments (
    comment_id int primary key auto_increment,
    post_id int not null,
    user_id int not null,
    content text not null,
    created_at datetime default current_timestamp,
    constraint fk_comments_posts foreign key (post_id) references posts(post_id),
    constraint fk_comments_users foreign key (user_id) references users(user_id)
);

-- 4. bảng likes
create table likes (
    like_id int primary key auto_increment,
    user_id int not null,
    post_id int not null,
    created_at datetime default current_timestamp,
    constraint uq_user_post unique(user_id, post_id),
    constraint fk_likes_users foreign key (user_id) references users(user_id),
    constraint fk_likes_posts foreign key (post_id) references posts(post_id)
);

-- 5. bảng friends
create table friends (
    friendship_id int primary key auto_increment,
    user_id int not null,
    friend_id int not null,
    status varchar(20) check(status in ('pending', 'accepted')),
    created_at datetime default current_timestamp,
    constraint chk_not_self_friend check(user_id <> friend_id),
    constraint fk_friends_user foreign key (user_id) references users(user_id),
    constraint fk_friends_friend foreign key (friend_id) references users(user_id)
);

-- 6. bảng post logs (yêu cầu mở rộng)
create table post_logs (
    log_id int primary key auto_increment,
    post_id int,
    post_content text,
    deleted_at datetime default current_timestamp
);

-- CHỨC NĂNG 1: VIEW HỒ SƠ NGƯỜI DÙNG


create view view_user_info as

select 
    user_id,
    username,
    email,
    created_at
from users;

-- CHỨC NĂNG 2: THÊM TÀI KHOẢN MỚI


delimiter //

create procedure sp_add_user(

    in p_username varchar(50), 
    in p_password varchar(255), 
    in p_email varchar(100)

)

begin
    if exists (

        select 1 
        from users 

        where username = p_username 
        or email = p_email

    ) then

        -- signal:
        -- Tạo lỗi thủ công

        signal sqlstate '45000' 

        set message_text = 
        'username hoặc email đã tồn tại!';

    else

        -- insert into:
        -- Thêm user mới vào database

        insert into users(
            username, 
            password, 
            email
        )

        values (
            p_username, 
            p_password, 
            p_email
        );

    end if;

end //

delimiter ;

-- CHỨC NĂNG 3: TỰ ĐỘNG ĐẾM LIKE VÀ COMMENT

delimiter //

create trigger tg_after_like_insert 

after insert 
on likes 

for each row

begin

    update posts 

    set like_count = like_count + 1 

    where post_id = new.post_id;

end //



create trigger tg_after_like_delete 

after delete 
on likes 

for each row

begin
    update posts 

    set like_count = 

    if(
        like_count > 0, 
        like_count - 1, 
        0
    )

    where post_id = old.post_id;

end //



create trigger tg_after_comment_insert 

after insert 
on comments 

for each row

begin
    update posts 

    set comment_count = comment_count + 1 

    where post_id = new.post_id;

end //



create trigger tg_after_comment_delete 

after delete 
on comments 

for each row

begin

    -- Giảm comment_count khi xóa comment

    update posts 

    set comment_count = 

    if(
        comment_count > 0, 
        comment_count - 1, 
        0
    )

    where post_id = old.post_id;

end //

delimiter ;



-- CHỨC NĂNG 4: THỐNG KÊ HOẠT ĐỘNG USER

delimiter //

create procedure sp_user_activity_report()

begin

    select 

        u.user_id,
        u.username, 

        count(distinct p.post_id) 
        as total_posts,

        count(distinct l.like_id) 
        as total_likes_given,

        count(distinct c.comment_id) 
        as total_comments_made

    from users u

    left join posts p 
    on u.user_id = p.user_id
    
    left join likes l
    on u.user_id = l.user_id
    
    left join comments c 
    on u.user_id = c.user_id

    group by 
    u.user_id, 
    u.username;

end //

delimiter ;


-- CHỨC NĂNG 5: XÓA USER BẰNG TRANSACTION

delimiter //

create procedure sp_delete_user

(in p_user_id int)

begin

    begin

        rollback;

        -- rollback:
        -- Khôi phục dữ liệu ban đầu

        signal sqlstate '45000' 

        set message_text = 
        'lỗi rollback giao dịch xóa!';

    end;

    -- Bắt đầu transaction

    start transaction;

        -- Xóa likes liên quan

        delete from likes 

        where user_id = p_user_id 

        or post_id in (

            select post_id 
            from posts 
            where user_id = p_user_id

        );
        
        -- Xóa comments liên quan

        delete from comments 

        where user_id = p_user_id 

        or post_id in (

            select post_id 
            from posts 
            where user_id = p_user_id

        );
        
        -- Xóa quan hệ bạn bè

        delete from friends 

        where user_id = p_user_id 

        or friend_id = p_user_id;
        
        -- Xóa bài viết

        delete from posts 

        where user_id = p_user_id;
        
        -- Xóa user cuối cùng

        delete from users 

        where user_id = p_user_id;

    -- commit:
    -- Lưu thay đổi vĩnh viễn

    commit;

end //

delimiter ;


-- Nếu có lỗi:
-- rollback toàn bộ

-- Nếu thành công:
-- commit toàn bộ dữ liệu

-- CHỨC NĂNG 6: KIỂM SOÁT KẾT BẠN

delimiter //

create trigger tg_before_friend_insert 

before insert 
on friends 

for each row

begin

    -- Kiểm tra tự kết bạn

    if new.user_id = new.friend_id then

        signal sqlstate '45000' 

        set message_text = 
        'không thể tự kết bạn!';

    end if;



    -- Kiểm tra dữ liệu trùng
    -- hoặc kết bạn đảo chiều

    if exists (

        select 1 

        from friends 

        where 

        (user_id = new.user_id and friend_id = new.friend_id) 

        or 

        (
            user_id = new.friend_id 
            and friend_id = new.user_id
        )

    ) then

        signal sqlstate '45000' 

        set message_text = 
        'mối quan hệ đã tồn tại!';

    end if;

end //

delimiter ;

-- Trigger này giúp:
-- 1. Chặn tự kết bạn
-- 2. Chặn dữ liệu trùng
-- 3. Chặn kết bạn đảo chiều
-- 4. Đảm bảo toàn vẹn dữ liệu